<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/openapi

Generic OpenAPI 3.0 / 3.1 (and Swagger 2.0) HTTPS connection provider with strict read/write separation, SSRF protection, secret redaction, and Inbox approval gates on mutating calls.

This module installs independently into a [KickSide](https://kickside.ai) host.

## Quick start

In **System → Modules**, select `kickside/openapi` from the Wippy Hub and apply the install plan. Create a new **OpenAPI** connection under **Connections** with:

- **Base URL:** Canonical public `https://` origin (port 443 only; optional base path prefix).
- **Auth mode:** `none`, `bearer`, `api_key_header`, `api_key_query`, or `basic`.
- **Credentials:** Secret token/key/password stored in encrypted private component context (never exposed to agents or error messages).
- **OpenAPI spec:** Either inline JSON (`spec_json`) or a public HTTPS URL (`spec_url`) fetched under the same SSRF guard.

## Agent capabilities and MCP presets

| Capability / Preset | Tools | Scopes | Approval |
| --- | --- | --- | --- |
| **OpenAPI Reader** (`openapi_reader`) | `OpenAPIListOperations`, `OpenAPIDescribeOperation`, `OpenAPIRead` | `state.read` | Read-only (`GET`/`HEAD` only) |
| **OpenAPI Operator** (`openapi_operator`) | All Reader tools + `OpenAPIWrite` | `state.read`, `state.write` | `approval.required: true` on `OpenAPIWrite` |

- `OpenAPIRead` strictly enforces `GET` and `HEAD` — `POST`, `PUT`, `PATCH`, and `DELETE` are rejected.
- `OpenAPIWrite` requires component `WRITE` access, `state.write` scope, and Inbox approval (`approval: { required: true, approve_all: true }`).

## Security guarantees

- **Defense-in-depth SSRF protection:** Both function-scoped runtime policies (`http_client.private_ip` deny + `http://` request deny) and module-level URL validation enforce public HTTPS on port `443`, block loopback/RFC1918/CGNAT/link-local/metadata/IPv6/`.local`/`.internal` hosts, block path traversal (`..`, `%2e`, `%2f`, `%5c`), pin requests strictly to the configured `base_url` origin, refuse cross-origin redirects, and cap response/spec sizes.
- **Zero secret leakage:** Credential headers and query-key secrets are never returned in responses or error text.
- **Multi-user isolation:** Every call validates the caller's live actor and component `READ` (or `WRITE`) access.

## Development

```sh
make -C openapi lockrefresh
make -C openapi lint test
make -C openapi test-pg
```

See [src/README.md](src/README.md) for registry entries, contracts, and tool schemas.
