<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Asana Safety Model, Allowlists, and Transport Guardrails

`kickside/asana` is designed to fail closed at every authentication, authorization, scope, and network boundary.

## 1. Admin-Only Policy Trust Boundary

- Connection policy fields (`access_mode`, `default_workspace_gid`, `allowed_workspace_gids`, `allowed_project_gids`, `timeout_seconds`, `webhook_secret`) are read exclusively from encrypted `private_context` and admin-validated `kickside.settings:settings`.
- User-writable `public_meta` is never trusted for policy enforcement, OAuth provider identity, or secret lookup.
- OAuth connections verify their authoritative provider (`provider == "asana"`) and lifecycle state (`connected` vs `needs_reauth` / `disabled`) through `kickside.oauth:oauth_connection_contract:get_info({})`.
- Non-transient `get_runtime_context` errors fail closed as `NOT_FOUND` so cross-user probes cannot enumerate connection existence. Transient storage or settings errors fail closed with retryable `UNAVAILABLE`.

## 2. Tighten-Only Workspace and Project Allowlists

- **Access mode ceiling:** When workspace `access_mode` is `read_only`, all mutations and sink writes fail closed with `PERMISSION_DENIED` regardless of per-connection settings. When workspace `access_mode` is `read_write`, individual connections can still tighten down to `read_only`.
- **Allowlist intersection:** If both workspace settings and connection `private_context` define `allowed_workspace_gids` or `allowed_project_gids`, KickSide computes their intersection. An empty intersection permits zero targets and fails closed.
- **Pre-dispatch verification on mutations:** Before mutating a task (`update_task`, `add_comment`, `add_task_to_project_section`) when allowlists are active, the connector fetches the task's workspace and project memberships and refuses the request with `PERMISSION_DENIED` if the task falls outside the allowlist.

## 3. Tool Separation and Approval Gates

- **Asana Reader (`asana_reader` / `preset.reader`):** 11 read-only tools requiring `state.read`.
- **Asana Writer (`asana_writer` / `preset.writer`):** adds `AsanaCreateTask`, `AsanaUpdateTask`, and `AsanaAddComment`.
- **Asana Operator (`asana_operator` / `preset.operator`):** adds `AsanaAddTaskToProjectSection`.
- Every write tool requires human approval (`approval: { required: true, approve_all: true }`), `state.read` + `state.write` MCP scopes, `ACCESS.WRITE`, `access_mode == "read_write"`, and explicit `confirm: true`.
- All tool schemas declare `additionalProperties: false` with explicit length/range bounds and numeric Asana GID patterns (`^[0-9]+$`).

## 4. Transport and Least-Privilege Security

- **HTTPS:443 Pinning:** Outbound traffic is pinned to `https://app.asana.com/api/1.0/` via both `url_guard` (RFC 3986 authority parsing, non-canonical IPv4, RFC 4291/6to4/Teredo/SIIT/NAT64 IPv6, CGNAT, and IMDS metadata host blocking) and `provider_http_egress_policy`.
- **Redirect & Response Hardening:** All 3xx redirects are refused unconditionally, `reply.url` must match both origin and path parity, response bodies are capped at 10 MiB, 5xx response bodies are suppressed, and Bearer/Basic tokens, JWTs, and connection secrets are redacted from error messages.
- **Rate Limits & Post-2xx Mutation Safety:** Requests run through `kickside.connection:capacity_http.wrap` honoring Asana `Retry-After` headers on HTTP 429. Malformed or empty 2xx responses on mutating requests (`POST`/`PUT`) return `retryable = false` and `post_2xx_ambiguous = true` so direct callers never double-submit mutations.
- **Zero-Wildcard Policies:** `module_access`, `module_runtime`, `reader_tools`, `writer_tools`, and `operator_tools` enumerate exact entry IDs with zero tool shadowing. `settings_admin_read` is attached exclusively to zero-egress `verify_webhook_signature`.
