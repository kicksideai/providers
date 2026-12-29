<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/s3

Universal **S3-Compatible Object Storage** connector for KickSide supporting **Cloudflare R2**, **Amazon S3**, **MinIO**, **Backblaze B2**, **DigitalOcean Spaces**, and **Wasabi** through a single provider-agnostic data-plane interface.

## What this module provides

- **Pure-Lua AWS SigV4 signing & presigning** (`AWS4-HMAC-SHA256`) for both header-authenticated S3 API calls and query-string presigned `GET` / `PUT` URLs (`X-Amz-Algorithm`, `X-Amz-Credential`, `X-Amz-Date`, `X-Amz-Expires`, `X-Amz-SignedHeaders=host`, `X-Amz-Signature`).
- **Blast-radius guardrails** enforced server-side on every call:
  - `access_mode` defaults to `read_only`; writes require both `access_mode = "read_write"` and component `WRITE` access.
  - `allowed_buckets` defaults strictly to `[default_bucket]` when empty.
  - `allowed_prefix` restricts every list, head, read, presign, write, copy, and delete key to a single prefix namespace.
  - `max_object_bytes` bounds text downloads and uploads (default `10485760` bytes / 10 MB).
  - `max_presign_seconds` bounds presigned URL lifetimes (default `3600`s, hard cap `86400`s).
  - `S3DeleteObject` deletes a single object key only and requires `confirm: true`.
- **Typed downstream contract (`kickside.s3:client`)** so Workflows, KB10 ingestion pipelines, and ML/RunPod artifact staging can read, write, and presign objects without ever accessing raw S3 credentials.
- **Agent capabilities & MCP presets**:
  - **S3 Reader** (`s3_reader` / `preset.reader`): `S3ListBuckets`, `S3ListObjects`, `S3HeadObject`, `S3GetObjectText`, `S3PresignGetUrl`.
  - **S3 Publisher** (`s3_publisher`): all 5 read tools plus approval-gated `S3PutObjectText`, `S3PresignPutUrl`, `S3CopyObject` (zero delete).
  - **S3 Operator** (`s3_operator` / `preset.operator`): all 5 read tools plus all 4 approval-gated write tools including `S3DeleteObject`.
- **Pullable Automation Source (`kickside.s3.source:s3_objects`)** implementing `kickside.data:pullable` (`coverage.mode = "complete"` prefix passes) and `kickside.automation.port` for KB10 ingestion, Dashboards, and event-driven Workflows.
- **Opt-in Volatile Registry Overlay Projection (`kickside.s3.projected:<name>`)** (`project_storage_entry` defaults to `false`): when explicitly opted in with permanent scoped keys and `path_style = true`, projects into Wippy's node-local volatile `registry.overlay("kickside.s3:projection")` + RAM-only `env.storage.memory` (`kickside.s3.projection:secret_store`) using versioned `.ak.<fp16>` / `.sk.<fp16>` entries and canonical `${env:KICKSIDE_S3_<SLUG_HASH>_<FP16>_AK}` / `${env:KICKSIDE_S3_<SLUG_HASH>_<FP16>_SK}` placeholders on `config.aws` — **zero plaintext credentials in the registry and zero durable registry history versions**. `kickside/uploads` (`storage_s3` + `cloudstorage.get` grant) and `kickside/storage-s3` (`s3_resource` + `kickside.storage_s3.security:runtime` grant) bind directly via `cloudstorage.get()`. Hosts must never grant `env.get` on `*` or `KICKSIDE_S3_*` to general user scopes.
- **Attached documentation guides** under `connectors/s3/` covering Cloudflare R2 setup, AWS S3 IAM least-privilege policies, presigned staging for RunPod/external workers, and KB10/Uploads/Storage-S3/Workflow composition.

## Quick start

1. Create an S3-compatible credential pair (for example a **Cloudflare R2 API Token** with Object Read or Object Read & Write permissions, or an **AWS IAM** key scoped to a single bucket/prefix).
2. In **Connections → S3 Object Storage**, configure:
   - `provider_preset`: `cloudflare_r2` (default), `aws_s3`, or `minio_custom`.
   - `endpoint_url`: `https://<account_id>.r2.cloudflarestorage.com` for R2, `https://s3.<region>.amazonaws.com` for AWS S3, or your HTTPS S3-compatible endpoint.
   - `region`: `auto` for Cloudflare R2, or the target AWS region (e.g. `us-east-1`).
   - `default_bucket`: Required primary bucket name.
   - `access_key_id` / `secret_access_key` (and optional `session_token`): Stored encrypted in private component context.
   - `access_mode`: `read_only` (default) or `read_write`.
   - `allowed_buckets` & `allowed_prefix`: Optional strict scope guardrails.

## Registry namespaces

- `kickside.s3` — Module definition, dependencies, optional `endpoint_override` requirement, and `kickside.s3:client` contract.
- `kickside.s3.client` — SSRF `url_guard`, pure-Lua `sigv4`, S3 `xml` parser, HTTP `api` client, and ACL-enforcing `service`.
- `kickside.s3.connection` — `contract.binding` for `kickside.contract:component`, `kickside.connection:connection`, `kickside.contract:deletable`, and `kickside.s3:client`.
- `kickside.s3.security` — Exact-ID `module_access`, `module_runtime`, admin-only `projection_admin`, split `reader_tools` / `publisher_tools` / `operator_tools`, `secret_context_dispatch`, `secret_context_read`, `projection_registry_read`, `projection_dispatch`, `projection_monitor`, single-writer `projection_writer` policies, `deny_private_http`, and `deny_plain_http`.
- `kickside.s3.traits` — 5 read tools, 4 approval-gated write tools, 3 agent traits (`s3_reader`, `s3_publisher`, `s3_operator`), and 2 MCP presets (`preset.reader`, `preset.operator`).
- `kickside.s3.source` — `kickside.data:pullable` binding and `kickside.automation.port` entry `s3_objects`.
- `kickside.s3.projection` — Native `config.aws` + `cloudstorage.s3` registry projection (`storage_projection`) and boot reconciler (`reconciler.service`).
- `kickside.s3.docs` — Attached `wippy.documentation.page` guides (`connectors/s3/*`).
