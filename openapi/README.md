<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/openapi

Generic OpenAPI 3.0 / 3.1 (and Swagger 2.0) HTTPS connection provider with strict read/write separation, SSRF protection, secret redaction, and Inbox approval gates on mutating calls.

This module installs independently into a [KickSide](https://kickside.ai) host.

## Quick start

In **System → Modules**, select `kickside/openapi` from the Wippy Hub and apply the install plan. Create a new **OpenAPI** connection under **Connections** with:

- **Base URL:** Public `https://` address (port 443) with an optional base path, or an internal service when an administrator allows it.
- **Auth mode:** `none`, `bearer`, `api_key_header`, `api_key_query`, or `basic`.
- **Credentials:** Secret token/key/password stored in encrypted private component context (never exposed to agents or error messages).
- **OpenAPI spec:** Either inline JSON (`spec_json`) or a URL (`spec_url`) under the same rules as the base URL.

### Internal services

Connections reach public HTTPS services only. To connect a service on your own network, an administrator turns on **Settings → OpenAPI → Allow internal services**. Private and loopback addresses, internal host names, other ports, and `http://` then work for everyone who may use the connection. The change applies without a restart. In a cluster, the other nodes receive it on a best-effort basis, as every setting.

## Agent capabilities and MCP presets

| Capability / Preset | Tools | Scopes | Approval |
| --- | --- | --- | --- |
| **OpenAPI Reader** (`openapi_reader`) | `OpenAPIListOperations`, `OpenAPIDescribeOperation`, `OpenAPIRead` | `state.read` | Read-only (`GET`/`HEAD` only) |
| **OpenAPI Operator** (`openapi_operator`) | All Reader tools + `OpenAPIWrite` | `state.read`, `state.write` | `approval.required: true` on `OpenAPIWrite` |

- `OpenAPIRead` strictly enforces `GET` and `HEAD` — `POST`, `PUT`, `PATCH`, and `DELETE` are rejected.
- `OpenAPIWrite` requires component `WRITE` access, `state.write` scope, and Inbox approval (`approval: { required: true, approve_all: true }`).

## Security guarantees

- **Defense-in-depth SSRF protection:** Unless an administrator allows internal services, both function-scoped runtime policies (`http_client.private_ip` deny + `http://` request deny) and module-level URL validation enforce public HTTPS on port `443` and block loopback/RFC1918/CGNAT/IPv6/`.local`/`.internal` hosts. In both cases the module blocks link-local and metadata addresses and path traversal (`..`, `%2e`, `%2f`, `%5c`), pins requests strictly to the configured `base_url` origin, applies the same address policies to every redirect, and caps response/spec sizes.
- **Zero secret leakage:** Credential headers and query-key secrets are never returned in responses or error text.
- **Multi-user isolation:** Every call validates the caller's live actor and component `READ` (or `WRITE`) access.

## Development

```sh
make -C openapi lockrefresh
make -C openapi lint test
make -C openapi test-pg
```

See [src/README.md](src/README.md) for registry entries, contracts, and tool schemas.
