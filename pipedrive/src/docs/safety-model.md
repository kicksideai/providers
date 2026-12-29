<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Pipedrive Safety Model, Pipeline Guardrails, and Transport Security

`kickside/pipedrive` enforces defense-in-depth guardrails across authentication, workspace policy trust boundaries, deal mutation limits, and outbound HTTP transport.

## 1. Tighten-Only Admin Policy Trust Boundary

Policy settings (`access_mode`, `allowed_pipeline_ids`, `max_deal_value`, `timeout_seconds`, `company_domain`, and `webhook_secret`) are read exclusively from encrypted `private_context` and admin-managed `kickside.settings:settings`. User-writable `public_meta` is never trusted. If `kickside.settings:settings` cannot be read, requests fail closed with retryable `errors.UNAVAILABLE`.

When both workspace settings and connection `private_context` define guardrails, tighten-only semantics apply:

- **Access mode:** Workspace `read_only` acts as a global kill-switch and always overrides a connection set to `read_write`. A connection set to `read_only` can tighten a `read_write` workspace.
- **Allowed pipeline IDs:** When both workspace and connection specify `allowed_pipeline_ids`, KickSide computes their intersection. If the intersection is empty, deal mutations fail closed with `PERMISSION_DENIED`. When an allowlist is active, `create_deal` requires an allowed `pipeline_id` (or a `stage_id` whose authoritative `pipeline_id` via `GET /api/v2/stages/{stage_id}` is allowed), and `update_deal` verifies the deal's existing `pipeline_id`, any requested target `pipeline_id`, and any requested `stage_id`'s authoritative `pipeline_id`.
- **Max deal value:** When both workspace and connection configure `max_deal_value`, the smaller limit wins (`min(workspace, connection)`). Any deal create or update whose `value` exceeds the effective cap is rejected with `PERMISSION_DENIED` before contacting Pipedrive.
- **Request timeout:** When both workspace and connection configure `timeout_seconds`, the stricter (smaller) timeout wins (`min(workspace, connection)`).

## 2. Authoritative OAuth State Enforcement

For OAuth 2.0 connections, KickSide opens `kickside.oauth:oauth_connection_contract` (`get_info`) and `kickside.oauth.runtime:connection` (`get_config`) to verify the authoritative `provider`, `connection_state`, and `oauth_token_fields` (`api_domain`). Only `provider == "pipedrive"` and `connection_state == "connected"` are allowed; missing, empty, unknown, `needs_reauth`, or `disabled` states fail closed immediately, as do foreign `api_domain` hosts and all non-transient `get_runtime_context` errors.

## 3. Layered Tool RBAC and Human Approval

Tools are separated into three least-privilege tiers with exact-ID security policies (zero `*` wildcards and zero tool shadowing in `module_access` or `module_runtime`):

- **Pipedrive Reader (`pipedrive_reader` / `reader_tools`):** 10 read-only tools (`state.read`) covering pipelines, stages, deals, persons, organizations, activities, item search, and users.
- **Pipedrive Writer (`pipedrive_writer` / `writer_tools`):** All 10 read tools plus 3 approval-gated lower-impact write tools (`PipedriveCreatePerson`, `PipedriveCreateActivity`, `PipedriveAddNote`).
- **Pipedrive Operator (`pipedrive_operator` / `operator_tools`):** All 10 read tools plus all 5 approval-gated write tools including `PipedriveCreateDeal` and `PipedriveUpdateDeal`.

Every mutating tool requires `approval: { required: true, approve_all: true }`, `ACCESS.WRITE`, effective `access_mode == "read_write"`, and explicit `confirm: true`.

## 4. Hardened Outbound HTTP Transport

- **Host and path pinning:** Company subdomains must match `^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$` (blocking `oauth.pipedrive.com` and arbitrary hosts). Both `url_guard` and `provider_http_egress_policy` restrict outbound requests to HTTPS port 443 on `([a-z0-9-]+\.)?pipedrive.com` under `/api/v1/` or `/api/v2/`.
- **SSRF and redirect defense:** RFC 3986 authority parsing rejects userinfo, fragments, control characters, path traversal, private/loopback/CGNAT/link-local/IMDS IPv4 literals (including decimal, octal, hex, and shorthand forms), and RFC 4291 / ULA / 6to4 / Teredo / SIIT / NAT64 IPv6 addresses. All 3xx responses are refused unconditionally and `reply.url` must match request origin and path parity.
- **Secret hygiene:** Personal API tokens use the `x-api-token` header exclusively. All errors and non-2xx diagnostics pass through canonical `kickside.contract:credential_redaction`. Response bodies are capped at 10 MiB and all 5xx bodies are completely suppressed.
- **Rate limiting and mutation safety:** Outbound requests are wrapped in `kickside.connection:capacity_http` honoring `Retry-After` and `X-RateLimit-Reset`. OAuth connections perform at most a single 401 token refresh retry. Malformed or empty 2xx mutation responses return `retryable = false` for direct callers to prevent duplicate side effects.
