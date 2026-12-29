<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Composing S3/R2 with KB10, Uploads, Storage S3, and Workflows

`kickside/s3` integrates cleanly with the rest of KickSide in three complementary ways:

1. **Opt-in Native Wippy Storage Registry Projection (`kickside.s3.projected:<name>`)** for `kickside/uploads` and `kickside/storage-s3`.
2. **Pullable Automation Source (`kickside.s3.source:s3_objects`)** for KB10 ingestion, Dashboards, and event-driven Workflows.
3. **Typed Service Contract (`kickside.s3:client`)** for Lua workflows and domain modules.

---

## 1. Mapping projected entries to `kickside/uploads` and `kickside/storage-s3`

Wippy's native `cloudstorage` module models S3/R2 buckets as a registry pair (`config.aws` + `cloudstorage.s3`). Storage projection is **explicitly opt-in** (`project_storage_entry` defaults to `false`). When an authorized administrator enables `project_storage_entry: true` (with permanent scoped keys — no STS `session_token` — and `path_style: true`), `kickside/s3` projects the connection purely into Wippy's **volatile registry overlay** (`registry.overlay("kickside.s3:projection")`) combined with a private RAM-only environment store (`kickside.s3.projection:secret_store`, `kind: env.storage.memory`):

- `kickside.s3.projected:<name>.ak.<fp16>` and `kickside.s3.projected:<name>.sk.<fp16>` (`kind: env.variable` backed by `env.storage.memory`, `meta.private: true`) — mapped to collision-free SHA-256 + 64-bit credential-fingerprint variable names `KICKSIDE_S3_<SLUG_HASH>_<FP16>_AK` and `KICKSIDE_S3_<SLUG_HASH>_<FP16>_SK` so slugs like `foo-bar` and `foo_bar` never collide and key rotation stages a new versioned pair without touching live credentials. Secret values live ONLY in volatile RAM via `env.set()` and are wiped strictly after `cloudstorage.s3` / `config.aws` removal or rotation switchover succeeds.
- `kickside.s3.projected:<name>.aws` (`kind: config.aws`, `meta.private: true`, `data` stores ONLY `region`, `access_key_id: "${env:KICKSIDE_S3_<SLUG_HASH>_<FP16>_AK}"`, and `secret_access_key: "${env:KICKSIDE_S3_<SLUG_HASH>_<FP16>_SK}"` — **zero plaintext credentials and zero deprecated `*_env` fields in any registry entry or registry version history**).
- `kickside.s3.projected:<name>` (`kind: cloudstorage.s3`, `data.config: kickside.s3.projected:<name>.aws`).

Because projection uses node-local volatile `registry.overlay("kickside.s3:projection")` and `env.storage.memory`, it creates **zero durable registry commits or history snapshots** and never writes plaintext secrets to the registry. Every node runs its own DB-authoritative single-writer `kickside.s3.projection:reconciler.service` actor registered with `process.registry.LOCAL`, which serializes all node-local sync, remove, and reconcile operations (passing only `component_id` over IPC — zero plaintext credentials ever cross IPC!) so `(env.set, registry.overlay)` transitions are strictly atomic on the node and only `projection_writer` holds overlay-write and `env.set` permissions. Because Wippy's event bus is node-local, `wake_reconcilers` triggers immediate reconciliation on the local node where a lifecycle event runs, while other nodes in a multi-node cluster converge independently via their 60-second `RECONCILE_INTERVAL` ticker.

Projected entries can also be triggered explicitly via `sync_projected_storage` (gated by both `kickside.s3.security:projection_admin` policy and component `ADMIN` access — never granted to ordinary users via `module_access` or `module_runtime`). Deleting the connection (with `ACCESS.DELETE`) or disabling/invalidating projection removes the overlay entries and wipes RAM cleanly.

### Important security boundary for `env.variable` and `config.aws` entries

In Wippy's registry, `meta.private: true` hides an entry from UI and catalog discovery, **not** from callers holding explicit `env.get` or `registry.get` grants. Furthermore, Wippy's `env.get` and `env.get_all()` authorize against **environment variable names** (`KICKSIDE_S3_*`), not registry entry IDs. Hosts must **never** grant `env.get` on `*` or `KICKSIDE_S3_*` to general, user, or agent scopes. Only Wippy's internal `config.aws` decoder resolves `${env:KICKSIDE_S3_<SLUG_HASH>_<FP16>_AK}` and `${env:KICKSIDE_S3_<SLUG_HASH>_<FP16>_SK}` from volatile RAM.

### Finding the projected entry ID

- Call `client:sync_projected_storage({})` (requires `kickside.s3.security:projection_admin` and component `ADMIN` access) or `client:get_projected_entry({})` — or check `projected_entry_id` reported by `test_connection` / `discover_resources` (which are strictly read-only and never mutate the registry).
- Optionally set `projected_entry_name` (advanced field, `^[a-z0-9][a-z0-9_-]{1,62}$`) to give the entry a stable, human-readable slug. Name collisions with entries owned by another connection are rejected automatically.

### Binding into `kickside/uploads` (`storage_s3`)

Configure both the `kickside.uploads:storage_s3` requirement and runtime `cloudstorage.get` grant (`kickside.uploads:storage_runtime_policy`) for the projected `cloudstorage.s3` entry ID:

```yaml
- name: dep.kickside.uploads
  kind: ns.dependency
  component: kickside/uploads
  parameters:
    - name: kickside.uploads:storage_s3
      value: kickside.s3.projected:r2-uploads
```

Ensure the host's uploads runtime security policy (`kickside.uploads:storage_runtime_policy` or equivalent `cloudstorage.get` grant) permits `cloudstorage.get` on `kickside.s3.projected:r2-uploads` (and never `registry.get` on `kickside.s3.projected:*.aws`).

### Binding into `kickside/storage-s3` (`s3_resource`)

`kickside/storage-s3` discovers `cloudstorage.s3` entries filtered by `kickside.storage_s3.security:runtime`. Add the exact projected `cloudstorage.s3` ID (`kickside.s3.projected:r2-uploads`) to `kickside.storage_s3.security:runtime`'s `policy.resources` (granting `cloudstorage.get` / discovery for that entry only) and configure `s3_resource: kickside.s3.projected:r2-uploads`.

---

## 2. Polling objects with `kickside.s3.source:s3_objects`

`kickside.s3.source:s3_objects` implements `kickside.data:pullable` and registers as a `kickside.automation.port`. Because S3 `ListObjectsV2` enumerates keys lexicographically, each full prefix scan emits `coverage = { mode = "complete", pass_key, scope_key, final }`. Unchanged objects deduplicate via `dedup_key = "<key>:<etag>:<last_modified>"`, while modified objects re-emit cleanly with their new ETag/timestamp.

Each pulled item payload emits:

```json
{
  "provider": "s3",
  "id": "my-bucket/docs/architecture.md",
  "bucket": "my-bucket",
  "key": "docs/architecture.md",
  "etag": "d41d8cd98f00b204e9800998ecf8427e",
  "size": 4096,
  "last_modified": "2026-12-01T12:00:00.000Z",
  "storage_class": "STANDARD"
}
```

Use `s3_objects` as a Data Sync source to:
- Detect new or updated markdown, JSON, or text documents (via `etag` and `last_modified`) and trigger **KB10** ingestion workflows that fetch bodies with `S3GetObjectText` or `kickside.s3:client`.
- Build **Dashboards** tracking dataset inventory, prefix storage usage, and fresh artifact arrivals.
- Trigger **Workflows** whenever a new training checkpoint or report lands under a watched prefix.
