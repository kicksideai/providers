<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Pipedrive CRM Data Syncs, Deal Sink, and Webhooks v2 Verification

## 1. Pullable CRM Sources (`kickside.data:pullable`)

`kickside/pipedrive` provides three incremental CRM data sources powered by Pipedrive API v2 cursor pagination (`cursor` + `limit=100`), `sort_by=update_time`, `sort_direction=asc`, and `updated_since`:

- **`pipedrive_deals` (`kickside.pipedrive.source:deals_source`):** Syncs Pipedrive deals with optional `pipeline_id`, `stage_id`, `status`, and `backfill_since` filters. Deleted deals (`is_deleted == true` or `status == "deleted"`) emit `op = "delete"`.
- **`pipedrive_persons` (`kickside.pipedrive.source:persons_source`):** Syncs Pipedrive persons with optional `org_id` and `backfill_since` filters.
- **`pipedrive_organizations` (`kickside.pipedrive.source:organizations_source`):** Syncs Pipedrive organizations with optional `backfill_since` filter.

Key sync guarantees:

- **Deterministic versioning:** Every item emits a fixed-width UTC RFC3339NANO `source_version` derived from `update_time` (falling back to `add_time`) and a stable `item_key` scoped by Pipedrive domain (`pipedrive:<domain>:<entity>:<id>`).
- **Non-bricking bounded cursors:** Same-second watermark ties are tracked in a deterministically sorted `seen_at_wm` map, and serialized cursors are guaranteed to remain within the 256 KiB ceiling so large CRM accounts never brick sync state.
- **Full-key reconcile:** Every source registers `reconcile.pull_keys` (`pull_deals_keys`, `pull_persons_keys`, `pull_organizations_keys`) that runs a clean full-key sweep without delta watermarks or source filters, lists archived deals through `/api/v2/deals/archived`, and excludes deleted records (`op == "delete"`). Because Pipedrive API v2 omits deleted deals, persons, and organizations from default list endpoints, deletion sync relies on `reconcile.pull_keys` by default.

## 2. Writable Deal Sink (`kickside.data:writable`)

`pipedrive_deal` (`kickside.pipedrive.sink:pipedrive_deal_sink`) implements `operations: { upsert: {} }` with `delivery: at_most_once`:

- **Create vs Update:** When `dest_ref` is absent, the sink creates a deal via `POST /api/v2/deals` and returns `dest_ref = { entity: "Deal", domain: "<domain>", id: <id> }`. When `dest_ref` is present, it validates strict schema and domain parity (failing closed as `invalid_request`, `scope = "item"` on mismatch) and patches via `PATCH /api/v2/deals/{id}`.
- **Pre-send guardrails:** `read_only` mode, disallowed `pipeline_id`, empty pipeline intersection, `max_deal_value` violations, or `PERMISSION_DENIED` return a structured `DataError` with `code = "permission_denied"`, `retriable = false`, `scope = "connection"`.
- **Ambiguous post-2xx mutation handling:** If Pipedrive returns a 2xx response with empty/malformed JSON or a missing deal ID after a mutation was sent, the sink returns `code = "provider_unavailable"`, `retriable = true`, `scope = "provider"` so the `at_most_once` sync engine marks the item `UNCERTAIN` with zero automatic retry.

## 3. Zero-Egress Webhooks v2 Verification and Normalization

Pipedrive Webhooks v2 delivers JSON payloads shaped as `{ meta: { action, entity, entity_id, version, company_id, user_id, timestamp, attempt, correlation_id }, data, previous }` and authenticates deliveries using HTTP Basic Authentication (`http_auth_user` / `http_auth_password`).

- **`verify_webhook_request` (`kickside.pipedrive.connection:verify_webhook_request`):** Secret-isolated entrypoint with zero outbound HTTP policies and zero `service` import. It is the only entrypoint in the module granted `settings_admin_read` so it can read `private_context.webhook_secret` or the admin workspace setting `kickside.pipedrive.oauth:webhook_secret`. It verifies `Authorization: Basic ...` credentials (either full `user:password` or password-only) and optional `X-Pipedrive-Webhook-Secret` / `X-Webhook-Secret` headers in constant time via `crypto.constant_time_compare`.
- **`normalize_webhook_payload` (`kickside.pipedrive.connection:normalize_webhook_payload`):** Pure zero-policy function with zero connection, secret, or HTTP imports. It validates `meta.action` and `meta.entity`, computes canonical `event_type` (`<action>.<entity>`, e.g. `create.deal`, `change.person`), lists sorted `changed_fields` from `previous`, and redacts sensitive patterns from `data` and `previous`.
