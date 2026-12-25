<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/runpod module reference

## Registry namespaces

- `kickside.runpod` — `ns.definition`, host dependencies (`kickside/component`, `kickside/connection`, `kickside/contract`), and the public typed service contract `kickside.runpod:client`.
- `kickside.runpod.client` — HTTPS:443 `api.runpod.io` allowlist / ID validator / secret redactor (`url_guard`), RunPod REST API v2 + GraphQL fallback client (`api`), and connection-scoped executor enforcing ACLs, `read_only` mode, and `max_hourly_usd` (`service`).
- `kickside.runpod.connection` — `contract.binding` implementing `kickside.contract:component`, `kickside.connection:connection`, `kickside.contract:deletable`, and `kickside.runpod:client`.
- `kickside.runpod.security` — Exact-ID `module_access` and `module_runtime` policies (zero `*` wildcards), `secret_context_dispatch`, `secret_context_read`, `deny_private_http`, and `deny_plain_http`.
- `kickside.runpod.traits` — 6 read tools, 4 confirmation-gated mutating tools (`approval.required: true`), public traits (`runpod_reader`, `runpod_operator`), and MCP presets (`preset.reader`, `preset.operator`).

## Contracts

- `kickside.connection:connection`: `get_status`, `test_connection`, `discover_resources`
- `kickside.contract:component`: `get_status`
- `kickside.contract:deletable`: `delete`
- `kickside.runpod:client`: `list_pods`, `get_pod`, `list_gpu_types`, `list_endpoints`, `list_templates`, `list_network_volumes`, `create_pod`, `start_pod`, `stop_pod`, `terminate_pod`
