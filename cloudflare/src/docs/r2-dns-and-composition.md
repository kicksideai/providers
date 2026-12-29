<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Cloudflare R2 Staging, DNS Safety, and KickSide Composition

`kickside/cloudflare` is designed to compose cleanly across AI agents, MCP clients, downstream Lua modules, and KickSide Automations.

## Role-tiered agent capabilities & MCP presets

Grant the narrowest capability an agent or operator needs:

- **Cloudflare Reader** (`kickside.cloudflare.traits:cloudflare_reader`, MCP preset `preset.reader`): 15 read-only tools across token verification, accounts, R2 buckets/CORS/lifecycle/domains, zones, DNS records, Workers, KV namespaces, and Tunnels (`state.read`).
- **Cloudflare R2 Operator** (`kickside.cloudflare.traits:cloudflare_r2_operator`, MCP preset `preset.r2_operator`): All 15 read tools plus 6 approval-gated R2 write tools (`CloudflareCreateR2Bucket`, `CloudflareDeleteR2Bucket`, `CloudflarePutR2BucketCors`, `CloudflareDeleteR2BucketCors`, `CloudflarePutR2BucketLifecycle`, `CloudflareDeleteR2BucketLifecycle`).
- **Cloudflare DNS & Cache Operator** (`kickside.cloudflare.traits:cloudflare_dns_operator`, MCP preset `preset.dns_operator`): All 15 read tools plus 4 approval-gated DNS & cache tools (`CloudflareCreateDnsRecord`, `CloudflareUpdateDnsRecord`, `CloudflareDeleteDnsRecord`, `CloudflarePurgeCache`).
- **Cloudflare Operator** (`kickside.cloudflare.traits:cloudflare_operator`, MCP preset `preset.operator`): Full pack combining all 15 read tools and all 10 approval-gated mutating tools.

## R2 staging & lifecycle best practices

1. Create dedicated buckets per environment or workload (for example `ml-training-staging`, `ml-artifacts-prod`) and lock connections via `bucket_allowlist`.
2. Configure lifecycle policies (`CloudflarePutR2BucketLifecycle`) to abort incomplete multipart uploads and expire temporary staging prefixes automatically (use `CloudflareDeleteR2BucketLifecycle` with `confirm: true` to clear lifecycle rules).
3. Restrict browser uploads/downloads via explicit CORS rules (`CloudflarePutR2BucketCors`, or clear with `CloudflareDeleteR2BucketCors` + `confirm: true`) rather than wildcard origins where possible.
4. Deleting a bucket (`CloudflareDeleteR2Bucket`) requires `access_mode = "read_write"`, component `WRITE` access, human approval, and explicit `confirm: true`.

## DNS & cache purge safety

- Always inspect current records (`CloudflareListDnsRecords`) before calling `CloudflareCreateDnsRecord`, `CloudflareUpdateDnsRecord`, or `CloudflareDeleteDnsRecord`.
- Prefer targeted cache purges (`files`, `tags`, `hosts`, or `prefixes`) over `purge_everything: true` to avoid origin traffic spikes.
- `CloudflareDeleteDnsRecord` and `CloudflarePurgeCache` are destructive and require `access_mode = "read_write"`, component `WRITE` access, human approval, and explicit `confirm: true`.

## Composing `kickside.cloudflare:client` in downstream modules

Downstream KickSide modules (such as ML training pipelines provisioning R2 artifact buckets) open the typed `kickside.cloudflare:client` contract without ever reading the raw API token:

```lua
local component = require("component")

local cf, err = component.open(connection_id, component.ACCESS.WRITE, "kickside.cloudflare:client")
local created, c_err = cf:create_r2_bucket({
    bucket_name = "ml-checkpoints-staging",
    location_hint = "wnam",
    storage_class = "Standard",
})
```

## Pullable Automation Sources

The module also publishes `kickside.data:pullable` Automation Sources and `kickside.automation.port` descriptors for scheduled drift detection and inventory syncs:

- `kickside.cloudflare.source:r2_buckets` (`r2_buckets_source`) — Pulls R2 bucket inventory for a connected account (respects `bucket_allowlist`).
- `kickside.cloudflare.source:dns_records` (`dns_records_source`) — Pulls DNS records for a connected zone (respects `zone_allowlist`).
