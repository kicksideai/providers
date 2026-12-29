<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Cloudflare R2 setup guide

`kickside/s3` connects directly to **Cloudflare R2** using pure-Lua AWS Signature Version 4 (`AWS4-HMAC-SHA256`) on the S3-compatible data plane. Use `kickside/cloudflare` for control-plane tasks (creating buckets, CORS rules, lifecycle policies, and custom domains) and `kickside/s3` for reading, writing, presigning, and syncing objects.

## 1. Create a scoped R2 API token

1. Open the **Cloudflare Dashboard → R2 Object Storage → Manage R2 API Tokens → Create API token**.
2. Choose the narrowest permission level needed:
   - **Object Read only** for `read_only` connections, KB10 ingestion, and presigned downloads.
   - **Object Read & Write** for `read_write` connections, staging pipelines, or `kickside/uploads` storage projection.
3. Under **Specify bucket(s)**, restrict the token to only the target bucket(s) instead of *All buckets*.
4. Copy the generated **Access Key ID**, **Secret Access Key**, and your **Jurisdiction-specific S3 API endpoint**:
   - Standard global endpoint: `https://<account_id>.r2.cloudflarestorage.com`
   - EU jurisdiction endpoint: `https://<account_id>.eu.r2.cloudflarestorage.com`

## 2. Configure the KickSide S3 connection

In **Connections → S3 Object Storage**, configure the fields as follows:

- `provider_preset`: `cloudflare_r2`
- `endpoint_url`: `https://<account_id>.r2.cloudflarestorage.com` (or your EU jurisdiction endpoint)
- `region`: `auto`
- `default_bucket`: Your primary R2 bucket name
- `access_key_id`: R2 API token Access Key ID
- `secret_access_key`: R2 API token Secret Access Key
- `path_style`: `true` (checked)
- `access_mode`: `read_only` (or `read_write` when uploads or mutations are required)
- `allowed_buckets`: Leave blank to restrict strictly to `default_bucket`, or provide a comma-separated allowlist
- `allowed_prefix`: Optional prefix guardrail (for example `kb-docs/` or `staging/`)
- `project_storage_entry`: Optional opt-in (`false` by default). Set to `true` only when you want to project `kickside.s3.projected:<name>` for `kickside/uploads` or `kickside/storage-s3`.

## 3. Notes on bucket-scoped R2 tokens

Bucket-scoped R2 API tokens cannot call `ListAllMyBuckets` (`GET /`) and return `403 AccessDenied` on account-wide bucket enumeration. `kickside/s3` handles this automatically:

- `test_connection` executes `ListObjectsV2 (max-keys=1)` directly against `default_bucket` (respecting `allowed_prefix`) without mutating registry state.
- `S3ListBuckets` falls back cleanly to the connection's `allowed_buckets` allowlist when upstream responds with `403 AccessDenied` on `ListAllMyBuckets`.
