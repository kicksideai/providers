<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# AWS S3 IAM least-privilege and prefix isolation

When connecting **Amazon S3** (or any S3-compatible provider with IAM policies), combine **provider-side IAM least privilege** with **KickSide connection guardrails** (`access_mode`, `allowed_buckets`, `allowed_prefix`, `max_object_bytes`, and `max_presign_seconds`).

## 1. Recommended IAM policy (read-only, single bucket and prefix)

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "ListAllowedPrefixOnly",
      "Effect": "Allow",
      "Action": ["s3:ListBucket"],
      "Resource": "arn:aws:s3:::acme-knowledge-prod",
      "Condition": {
        "StringLike": {
          "s3:prefix": ["kb-ingest/*", "kb-ingest/"]
        }
      }
    },
    {
      "Sid": "ReadObjectsUnderPrefix",
      "Effect": "Allow",
      "Action": ["s3:GetObject"],
      "Resource": "arn:aws:s3:::acme-knowledge-prod/kb-ingest/*"
    }
  ]
}
```

## 2. Recommended IAM policy (publisher without delete)

Grant `s3:PutObject` only on the staging prefix and omit `s3:DeleteObject` entirely when pairing with the **S3 Publisher** (`s3_publisher`) agent trait:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "ListStagingPrefix",
      "Effect": "Allow",
      "Action": ["s3:ListBucket"],
      "Resource": "arn:aws:s3:::acme-ml-artifacts",
      "Condition": {
        "StringLike": {
          "s3:prefix": ["staging/*", "staging/"]
        }
      }
    },
    {
      "Sid": "ReadWriteStagingObjectsNoDelete",
      "Effect": "Allow",
      "Action": ["s3:GetObject", "s3:PutObject"],
      "Resource": "arn:aws:s3:::acme-ml-artifacts/staging/*"
    }
  ]
}
```

## 3. Defense-in-depth inside KickSide

- **`access_mode`**: Defaults to `read_only`. All mutating methods (`put_object_text`, `presign_put_url`, `copy_object`, `delete_object`) fail with `PERMISSION_DENIED` unless `access_mode = read_write` AND the caller holds component `WRITE` access.
- **`allowed_buckets`**: Defaults strictly to `[default_bucket]` when empty. Any request targeting an unlisted bucket is denied before signing.
- **`allowed_prefix`**: Every list, head, read, presign, put, copy (`source_key` and `dest_key`), and delete key must start with `allowed_prefix`.
- **`S3DeleteObject`**: Deletes a single object key only (no prefix or bulk deletes) and requires `confirm: true` plus human approval.
- **Temporary STS credentials**: Supply `session_token` (advanced field) for data-plane calls; `kickside/s3` signs `X-Amz-Security-Token` in headers and presigned URLs. Wippy's Go `http_client` follows redirects inside Go before returning `reply.url` to Lua; Go's `net/http` strips `Authorization` and `Cookie` on cross-host redirects, **not** `X-Amz-Security-Token`. Therefore `api.lua`'s post-response `reply.url` check rejects redirected responses on all HTTP methods (including `GET` and `HEAD`) for STS-authenticated connections (and rejects cross-origin redirects on non-`GET`/`HEAD` write/delete methods, while validating final redirect URLs against `url_guard` on non-STS `GET`/`HEAD`) as defense-in-depth — it cannot prevent Go from sending `X-Amz-Security-Token` on a redirect hop — so STS connections **must** target canonical regional S3 endpoints (never redirect-issuing global endpoints). Native Wippy `config.aws` storage projection does not support temporary STS session tokens and fails closed if `project_storage_entry` is enabled alongside `session_token`.
- **Outbound HTTP security**: Every outbound HTTP function enforces `deny_private_http` and `deny_plain_http` policies in Wippy's Go HTTP client (evaluated on redirect hops, with Go `net/http` stripping `Authorization` and `Cookie` on cross-host redirects), combined with `url_guard` host/path validation (blocking private/octal/obfuscated IPs) and post-response `reply.url` origin checks.
