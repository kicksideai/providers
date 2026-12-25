<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/openapi module reference

## Registry namespaces

- `kickside.openapi` — `ns.definition` and host dependencies (`kickside/component`, `kickside/connection`, `kickside/contract`).
- `kickside.openapi.client` — SSRF/origin guard (`url_guard`), OpenAPI 3.0/3.1 & Swagger 2.0 JSON parser (`spec`), bounded redirect-safe HTTP client (`http`), and connection-scoped executor (`service`).
- `kickside.openapi.connection` — `contract.binding` implementing `kickside.contract:component`, `kickside.connection:connection`, and `kickside.contract:deletable`.
- `kickside.openapi.security` — Exact-ID `module_access` policy (no namespace wildcards), private `module_runtime`, `secret_context_dispatch`, `secret_context_read`, `deny_private_http`, and `deny_plain_http`.
- `kickside.openapi.traits` — Public tools (`OpenAPIListOperations`, `OpenAPIDescribeOperation`, `OpenAPIRead`, `OpenAPIWrite`), public traits (`openapi_reader`, `openapi_operator`), and MCP presets (`preset.reader`, `preset.operator`).

## Contracts

- `kickside.connection:connection`: `get_status`, `test_connection`, `discover_resources`
- `kickside.contract:component`: `get_status`
- `kickside.contract:deletable`: `delete`

## Security

Every HTTP-calling function attaches `secret_context_dispatch`, `secret_context_read` (scoped strictly to `kickside.openapi.connection:connection`), `deny_private_http`, and `deny_plain_http`.
