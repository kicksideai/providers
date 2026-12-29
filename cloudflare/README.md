<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/cloudflare

Cloudflare connection provider for KickSide targeting the official **Cloudflare REST API v4** (`https://api.cloudflare.com/client/v4`).

This module installs independently into a [KickSide](https://kickside.ai) host and serves AI agents/MCP tools, Automation Sources (`kickside.data:pullable`), and downstream KickSide modules (such as R2 bucket provisioning for ML training and artifact storage workflows) through a typed public contract (`kickside.cloudflare:client`) — callers never read the raw API token.

## Quick start

1. Create a scoped API Token in **Cloudflare Dashboard → My Profile → API Tokens**. Use least-privilege read-only permissions unless you explicitly need R2, DNS, or cache mutations.
2. In **Connections → Cloudflare**, configure:
   - **Cloudflare API Token** (`api_token`): Stored encrypted in private component context; never returned or logged.
   - **Access mode** (`access_mode`): `read_only` (default, recommended) or `read_write` (permits approval-gated R2, DNS, and cache purge actions).
   - **Default Account ID** (`account_id`): Optional default 32-character hex Cloudflare account ID used when R2, Workers, KV, or Tunnel calls omit `account_id`.
   - **Advanced** (collapsed by default):
     - `zone_allowlist`: Optional comma-separated list of allowed zone IDs (32-hex) or zone names restricting all zone, DNS, and cache operations.
     - `bucket_allowlist`: Optional comma-separated list of allowed R2 bucket names restricting all R2 read and write operations.
     - `timeout_seconds`: HTTP request timeout in seconds (`5`–`120`, default `30`).

## Agent capabilities and MCP presets

| Capability / Preset | Tools | Scopes | Approval |
| --- | --- | --- | --- |
| **Cloudflare Reader** (`cloudflare_reader` / `preset.reader`) | 15 read tools (`CloudflareVerifyToken`, `CloudflareListAccounts`, `CloudflareGetAccount`, `CloudflareListR2Buckets`, `CloudflareGetR2Bucket`, `CloudflareGetR2BucketCors`, `CloudflareGetR2BucketLifecycle`, `CloudflareGetR2BucketDomains`, `CloudflareListZones`, `CloudflareGetZone`, `CloudflareListDnsRecords`, `CloudflareGetDnsRecord`, `CloudflareListWorkers`, `CloudflareListKvNamespaces`, `CloudflareListTunnels`) | `state.read` | Read-only (no mutations) |
| **Cloudflare R2 Operator** (`cloudflare_r2_operator` / `preset.r2_operator`) | All 15 read tools + `CloudflareCreateR2Bucket`, `CloudflareDeleteR2Bucket`, `CloudflarePutR2BucketCors`, `CloudflareDeleteR2BucketCors`, `CloudflarePutR2BucketLifecycle`, `CloudflareDeleteR2BucketLifecycle` | `state.read`, `state.write` | `approval.required: true` on all 6 R2 writes (`confirm: true` on deletes) |
| **Cloudflare DNS & Cache Operator** (`cloudflare_dns_operator` / `preset.dns_operator`) | All 15 read tools + `CloudflareCreateDnsRecord`, `CloudflareUpdateDnsRecord`, `CloudflareDeleteDnsRecord`, `CloudflarePurgeCache` | `state.read`, `state.write` | `approval.required: true` on all 4 DNS/cache writes (`confirm: true` on delete/purge) |
| **Cloudflare Operator** (`cloudflare_operator` / `preset.operator`) | Full pack: all 15 read tools + all 10 mutating tools | `state.read`, `state.write` | `approval.required: true` on all 10 writes (`confirm: true` on destructive ops) |

## Consuming `kickside.cloudflare:client` from downstream modules

Downstream KickSide modules and workflows invoke typed Cloudflare operations without ever handling the raw API token:

```lua
local component = require("component")

local client, err = component.open(connection_id, component.ACCESS.READ, "kickside.cloudflare:client")
local buckets, list_err = client:list_r2_buckets({})
```

For mutating operations (`create_r2_bucket`, `delete_r2_bucket`, `put_r2_bucket_cors`, `delete_r2_bucket_cors`, `put_r2_bucket_lifecycle`, `delete_r2_bucket_lifecycle`, `create_dns_record`, `update_dns_record`, `delete_dns_record`, `purge_cache`), open the connection with `component.ACCESS.WRITE`. The server enforces **both** component `WRITE` access **and** connection `access_mode == "read_write"` inside `kickside.cloudflare:client`, and destructive mutations (`delete_r2_bucket`, `delete_r2_bucket_cors`, `delete_r2_bucket_lifecycle`, `delete_dns_record`, `purge_cache`) additionally require `confirm = true`.

## Automation Sources (`kickside.data:pullable`)

- `kickside.cloudflare.source:r2_buckets` (`r2_buckets_source`) — Pulls Cloudflare R2 buckets for a connected account (obeys `bucket_allowlist`).
- `kickside.cloudflare.source:dns_records` (`dns_records_source`) — Pulls DNS records for a connected zone (obeys `zone_allowlist`).

## Security guarantees

- **Strict HTTPS:443 origin allowlist:** Function-scoped policies attach `provider_http_egress_policy` (`https://api.cloudflare.com/*`), `deny_private_http` (`http_client.private_ip`, `http_client.insecure_tls`, `http_client.unix_socket`), `deny_plain_http`, and `deny_metadata_http`. Wippy's `http_client` evaluates those policies on every redirect hop (`CheckRedirect`), `url_guard` restricts every outbound URL strictly to `https://api.cloudflare.com/client/v4` on port `443` (or a validated `endpoint_api` override), and `api.lua` rejects any returned `3xx` or mismatched `reply.url` origin as defense-in-depth.
- **Strict identifier validation & path encoding:** Account IDs and zone IDs must be 32-character hex strings, R2 bucket names must match RFC/R2 naming rules (`^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$`), DNS record types are validated against Cloudflare's allowlist, and all path segments and query parameters are percent-encoded.
- **Read-only default & allowlist guardrails:** Connections default to `read_only`, and optional `zone_allowlist` and `bucket_allowlist` guardrails restrict every read and write operation server-side.
- **Zero token leakage:** The connection API token and any `Bearer ...` or auth header values are redacted from all error messages and never returned to callers or logs.
- **Exact-ID least privilege:** `module_access`, `module_runtime`, `reader_tools`, `r2_operator_tools`, `dns_operator_tools`, and `operator_tools` enumerate every entry ID explicitly with zero `*` wildcards, wired via `kickside.cloudflare.security:user_security_scope`.

### Instance endpoints

| Requirement | Default |
| --- | --- |
| [`kickside.cloudflare:endpoint_api`](src/_index.yaml) | `https://api.cloudflare.com/client/v4` |

> Note: Overriding `kickside.cloudflare:endpoint_api` in non-default or local mock environments also requires matching host egress security policy overrides, because the module's bundled `provider_http_egress_policy`, `deny_private_http`, and `deny_plain_http` policies restrict runtime egress strictly to `https://api.cloudflare.com/*`.

## Development

```sh
make -C cloudflare lockrefresh
make -C cloudflare lint test
make -C cloudflare test-pg
```

See [src/README.md](src/README.md) and the bundled guides under [src/docs/](src/docs/) for registry entries, contracts, and composition recipes.
