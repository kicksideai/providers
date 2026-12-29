<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/cloudflare

Cloudflare API v4 connection provider for KickSide supporting R2 object storage, DNS/zones, cache purge, Workers, KV, and Tunnels with a read-only default, allowlist guardrails, approval-gated mutations, pullable Automation Sources, documentation guides, and a typed `kickside.cloudflare:client` service contract.

## Registry namespaces

- `kickside.cloudflare` — `ns.definition`, host dependencies (`kickside/component`, `kickside/connection`, `kickside/contract`), configurable `endpoint_api` requirement (`https://api.cloudflare.com/client/v4`), and the public typed service contract `kickside.cloudflare:client`.
- `kickside.cloudflare.client` — Strict HTTPS:443 `api.cloudflare.com` origin allowlist, identifier/bucket/DNS validators, allowlist parser, and token redactor (`url_guard`), Cloudflare API v4 HTTP client with envelope/error normalization and redirect denial (`api`), and connection-scoped service enforcing caller auth, component READ/WRITE ACLs, `read_only` mode, `confirm=true` on destructive ops, and `zone_allowlist`/`bucket_allowlist` guardrails (`service`).
- `kickside.cloudflare.connection` — `contract.binding` implementing `kickside.contract:component`, `kickside.connection:connection`, `kickside.contract:deletable`, and `kickside.cloudflare:client`.
- `kickside.cloudflare.source` — `kickside.data:pullable` Automation Sources (`r2_buckets_source`, `dns_records_source`) and `kickside.automation.port` entries (`r2_buckets`, `dns_records`).
- `kickside.cloudflare.docs` — Bundled `wippy.documentation.page` guides covering setup, API token permissions, R2 staging/lifecycle, DNS safety, and KickSide composition.
- `kickside.cloudflare.security` — Exact-ID `module_access`, `module_runtime`, `reader_tools`, `r2_operator_tools`, `dns_operator_tools`, and `operator_tools` policies (zero `*` wildcards), `user_security_scope` requirement (`kickside.security.groups:members`), `secret_context_dispatch`, `secret_context_read`, `provider_http_egress_policy`, `deny_private_http`, `deny_plain_http`, and `deny_metadata_http`.
- `kickside.cloudflare.traits` — 15 read tools, 10 confirmation-gated mutating tools (`approval.required: true`), 4 role-tiered public traits (`cloudflare_reader`, `cloudflare_r2_operator`, `cloudflare_dns_operator`, `cloudflare_operator`), and 4 MCP presets (`preset.reader`, `preset.r2_operator`, `preset.dns_operator`, `preset.operator`).

## Contracts

- `kickside.connection:connection`: `get_status`, `test_connection`, `discover_resources`
- `kickside.contract:component`: `get_status`
- `kickside.contract:deletable`: `delete`
- `kickside.data:pullable`: `pull` (on `r2_buckets_source` and `dns_records_source`)
- `kickside.cloudflare:client`: `verify_token`, `list_accounts`, `get_account`, `list_r2_buckets`, `get_r2_bucket`, `create_r2_bucket`, `delete_r2_bucket`, `get_r2_bucket_cors`, `put_r2_bucket_cors`, `delete_r2_bucket_cors`, `get_r2_bucket_lifecycle`, `put_r2_bucket_lifecycle`, `delete_r2_bucket_lifecycle`, `get_r2_bucket_domains`, `list_zones`, `get_zone`, `list_dns_records`, `get_dns_record`, `create_dns_record`, `update_dns_record`, `delete_dns_record`, `purge_cache`, `list_workers`, `list_kv_namespaces`, `list_tunnels`
