<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/s3

Universal **S3-Compatible Object Storage** provider for KickSide supporting **Cloudflare R2**, **Amazon S3**, **MinIO**, **Backblaze B2**, **DigitalOcean Spaces**, and **Wasabi**.

This module focuses exclusively on the **S3 data plane** (pure-Lua AWS SigV4 signing, custom S3/R2 endpoints, presigned GET/PUT URLs, bounded text read/write, object copy/delete, bucket & prefix allowlists, and a `kickside.data:pullable` object feed). Control-plane administration belongs to `kickside/cloudflare` and `kickside/aws`.

## Quick start

1. Create a scoped S3 credential pair:
   - **Cloudflare R2:** Dashboard → R2 → Manage R2 API Tokens → Create API token (Object Read or Object Read & Write scoped to specific buckets). Use `region = auto` and `endpoint_url = https://<account_id>.r2.cloudflarestorage.com`.
   - **Amazon S3:** Create a least-privilege IAM user/role scoped to specific bucket ARNs and prefixes. Use `endpoint_url = https://s3.<region>.amazonaws.com`.
   - **MinIO / Backblaze B2 / DigitalOcean Spaces / Wasabi:** Supply the HTTPS endpoint URL and matching region with `path_style = true`.
2. In **Connections → S3 Object Storage**, save the credentials and configure optional `allowed_buckets` (defaults strictly to `[default_bucket]`), `allowed_prefix`, and `access_mode` (`read_only` default).

## Agent capabilities & MCP presets

| Capability / Preset | Tools | Scopes | Approval |
| --- | --- | --- | --- |
| **S3 Reader** (`s3_reader`, `preset.reader`) | `S3ListBuckets`, `S3ListObjects`, `S3HeadObject`, `S3GetObjectText`, `S3PresignGetUrl` | `state.read` | Read-only |
| **S3 Publisher** (`s3_publisher`) | All 5 read tools + `S3PutObjectText`, `S3PresignPutUrl`, `S3CopyObject` | `state.read`, `state.write` | `approval.required: true` on all 3 writes (zero delete) |
| **S3 Operator** (`s3_operator`, `preset.operator`) | All 5 read tools + `S3PutObjectText`, `S3PresignPutUrl`, `S3CopyObject`, `S3DeleteObject` | `state.read`, `state.write` | `approval.required: true` on all 4 writes (`confirm: true` on delete) |

## Consuming `kickside.s3:client` from downstream modules

```lua
local component = require("component")

local client, err = component.open(connection_id, component.ACCESS.READ, "kickside.s3:client")
local listing, list_err = client:list_objects({ prefix = "datasets/" })
local signed, sign_err = client:presign_get_url({ key = "datasets/train.jsonl", expires_in = 900 })
```

## Mapping projected storage to `kickside/uploads` and `kickside/storage-s3`

Storage projection is **opt-in** (`project_storage_entry` defaults to `false`). When enabled with permanent scoped keys (no STS `session_token`) and `path_style = true`, `kickside/s3` projects into Wippy's volatile `registry.overlay("kickside.s3:projection")` backed by RAM-only `env.storage.memory` (`kickside.s3.projection:secret_store`) — writing **zero plaintext secrets into the registry and zero durable registry history versions**:

- `kickside.s3.projected:<name>.ak.<fp16>` / `.sk.<fp16>` (`kind: env.variable` mapped to SHA-256 + 64-bit fingerprint isolated `KICKSIDE_S3_<SLUG_HASH>_<FP16>_AK` / `_SK` variables in `env.storage.memory`, `meta.private: true`)
- `kickside.s3.projected:<name>.aws` (`kind: config.aws`, `data` contains only `${env:KICKSIDE_S3_<SLUG_HASH>_<FP16>_AK}` / `${env:KICKSIDE_S3_<SLUG_HASH>_<FP16>_SK}` placeholders, `meta.private: true`)
- `kickside.s3.projected:<name>` (`kind: cloudstorage.s3`)

Bind the projected `cloudstorage.s3` entry ID to `kickside/uploads` (`kickside.uploads:storage_s3` + `cloudstorage.get` grant on `kickside.uploads:storage_runtime_policy`) or `kickside/storage-s3` (`s3_resource` + `kickside.storage_s3.security:runtime`). Never grant `env.get` on `*` or `KICKSIDE_S3_*` to general user scopes. Deleting the connection or disabling projection removes the overlay entries and wipes RAM cleanly.

## Security guarantees

- **Strict HTTPS:443 SSRF guard:** Outbound requests enforce `deny_private_http` and `deny_plain_http` policies in Wippy's Go HTTP client (evaluated on every redirect hop, with Go `net/http` stripping `Authorization` and `Cookie` on cross-host redirects), combined with `url_guard` host/path validation and post-response `reply.url` origin verification.
- **Secret & 5xx redaction:** Access keys, secret keys, session tokens, `X-Amz-Signature`, and 5xx upstream error bodies are redacted before returning errors.
- **Exact-ID least privilege:** `module_access`, `module_runtime`, `projection_admin`, `reader_tools`, `publisher_tools`, and `operator_tools` enumerate exact entry IDs with zero `*` wildcards. Projection registry write privileges are attached only to `sync_projected_storage`, `delete`, and the reconciler service — never to data-plane methods.

## Development

```sh
make -C s3 lockrefresh
make -C s3 lint test
make -C s3 test-pg
```

See [src/README.md](src/README.md) for registry entries and contracts.
