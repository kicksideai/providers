<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Cloudflare Setup, API Token Permissions, and Guardrails

The `kickside/cloudflare` provider connects KickSide to the official **Cloudflare REST API v4** (`https://api.cloudflare.com/client/v4`) using scoped Cloudflare API Tokens stored encrypted in private component context.

## Creating a least-privilege Cloudflare API Token

Open **Cloudflare Dashboard → My Profile → API Tokens → Create Token** and grant only the permissions your workflows need:

- **Read-only inventory & monitoring** (`access_mode: read_only`, default): **Account Settings:Read**, **Workers R2 Storage:Read**, **Zone:Read**, **DNS:Read**, **Workers Scripts:Read**, **Workers KV Storage:Read**, **Cloudflare Tunnel:Read**.
- **R2 bucket provisioning & lifecycle** (`access_mode: read_write`): **Account Settings:Read**, **Workers R2 Storage:Edit**.
- **DNS & cache operations** (`access_mode: read_write`): **Zone:Read**, **DNS:Edit**, **Cache Purge:Purge** (scoped to specific zones).

Avoid using Global API Keys (`X-Auth-Key`). Scoped API Tokens support tight resource boundaries and instant revocation.

## Connection configuration & guardrails

In **Connections → Cloudflare**, configure:

- **Cloudflare API Token** (`api_token`): Stored encrypted (`secret_fields`, `read_access: admin`); never returned to callers or written to logs.
- **Access mode** (`access_mode`): Defaults to `read_only`. All mutating operations (`create_r2_bucket`, `delete_r2_bucket`, `put_r2_bucket_cors`, `delete_r2_bucket_cors`, `put_r2_bucket_lifecycle`, `delete_r2_bucket_lifecycle`, `create_dns_record`, `update_dns_record`, `delete_dns_record`, `purge_cache`) are refused server-side with `PERMISSION_DENIED` unless `access_mode == "read_write"` **and** the caller holds component `WRITE` access.
- **Default Account ID** (`account_id`): Optional 32-character hex account ID used when R2, Workers, KV, or Tunnel calls omit `account_id`.
- **Zone Allowlist** (`zone_allowlist`, Advanced): Optional comma-separated list of 32-hex zone IDs or domain names (for example `023e105f4ecef8ad9ca31a8372d0c353, example.com`). Every zone read, DNS operation, and cache purge is enforced against this list server-side.
- **R2 Bucket Allowlist** (`bucket_allowlist`, Advanced): Optional comma-separated list of R2 bucket names (for example `ml-datasets, model-checkpoints`). Every R2 read and write operation is restricted strictly to allowed buckets.
- **Request timeout** (`timeout_seconds`, Advanced): Bounded between `5` and `120` seconds (default `30`).

## Live connection probe & status

- `test_connection` performs a live probe: verifies token validity (`GET /user/tokens/verify`, with fallback to `GET /accounts/{account_id}/tokens/verify` for account-owned tokens) and checks account reachability without exposing the raw token. Narrowly scoped tokens without `Account:Read` still pass verification when the token status is `active`.
- `get_status` delegates to `kickside.connection:base_connection` and reports stored connection state without performing a live HTTP call.

## Outbound network & policy controls

- Every outbound HTTP function attaches `provider_http_egress_policy` (`https://api.cloudflare.com/*`), `deny_private_http` (`http_client.private_ip`, `http_client.insecure_tls`, `http_client.unix_socket`), `deny_plain_http`, and `deny_metadata_http`. Overriding `kickside.cloudflare:endpoint_api` in non-default environments also requires matching host egress security policy overrides.
- Wippy's `http_client` runtime evaluates those egress and private-IP policies on every redirect hop (`CheckRedirect`), blocking redirects to non-Cloudflare hosts, private IPs, metadata IPs, or plaintext HTTP before the hop is followed (and Go `net/http` strips `Authorization` across domains). As defense-in-depth, `api.lua` also rejects any returned `3xx` status or mismatched `reply.url` origin.
- `module_access`, `module_runtime`, `reader_tools`, `r2_operator_tools`, `dns_operator_tools`, and `operator_tools` enumerate exact entry IDs with zero `*` wildcards.
