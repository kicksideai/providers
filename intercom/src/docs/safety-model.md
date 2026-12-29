<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Intercom Connector Safety Model and Trust Boundaries

`kickside/intercom` enforces defense-in-depth across credential storage, outbound network egress, webhook verification, and write authorization.

## 1. Admin-Only Configuration Trust Boundary

In KickSide, `component.set_meta` requires component `WRITE` access rather than `admin` privileges. To prevent a non-admin collaborator from altering security-critical connection settings:

- `region`, `access_mode`, `default_admin_id`, `timeout_seconds`, `access_token`, and `client_secret` are read **exclusively** from admin-protected `private_context` via `component.get_runtime_context`.
- User-writable `public_meta` is never consulted when resolving regional origins, write permissions, default authorship, timeouts, or secrets.
- `timeout_seconds` is strictly validated as an integer in the range `5` through `120` and fails closed on invalid inputs with zero silent clamping.

## 2. Hardened Regional HTTP Egress and SSRF Guard

Every outbound HTTP entry point enforces both runtime Wippy security policies and in-process `url_guard` validation:

- **Policy-level egress pinning:** `provider_http_egress_policy` denies any `http_client.request` whose target URL does not match `^https://api(\.(eu|au))?\.intercom\.io(:443)?/`, reinforced by `deny_private_http`, `deny_plain_http`, and `deny_metadata_http`.
- **RFC 3986 authority and IP literal blocking:** `url_guard` splits authority strictly with `^([^/%?#]+)(.*)$`, pins HTTPS on port 443, and blocks standard and non-canonical IPv4 literals (decimal, hex, octal, shorthand), IPv6 literals (RFC 4291, loopback, link-local, ULA, IPv4-mapped, 6to4, Teredo, SIIT, NAT64), cloud metadata hostnames, userinfo (`@`), fragments (`#`), control characters, and path traversal.
- **Response integrity:** All `3xx` redirects are refused, final `response.url` must preserve exact origin and path parity, response bodies are capped at 10 MiB, malformed `2xx` JSON fails closed, `5xx` upstream bodies are suppressed (`[5xx response body redacted]`), and `url_guard.redact` scrubs explicit secrets, `Bearer` credentials, JWTs, and `dG9r:` tokens without altering normal prose.
- **Capacity pacing:** All API calls run through `capacity_http.wrap`, honoring both `Retry-After` and Intercom's `X-RateLimit-Reset` header so rate-limited connections back off cleanly across callers.

## 3. Policy and Function Isolation

- **Pure lifecycle handlers (`lifecycle.lua`):** `get_status` and `delete` delegate directly to `base_connection` with zero `service` import and zero secret or HTTP policies.
- **Pure webhook normalizer (`webhook_normalize.lua`):** `normalize_webhook_payload` operates strictly on the supplied JSON/table payload with zero `service` import, zero secret policies, and zero HTTP policies.
- **Secret-isolated webhook verifier (`webhook_verify.lua`):** `verify_webhook_signature` attaches only `secret_context_dispatch` and `secret_context_read`, carries zero outbound HTTP egress policies, and verifies `X-Hub-Signature` (`sha1=<40-hex>`) using `hash.hmac_sha1` and `crypto.constant_time_compare`.
- **Exact-ID least-privilege policies:** `module_access`, `module_runtime`, `reader_tools`, `support_tools`, and `operator_tools` enumerate exact entry IDs with zero `*` wildcards. `module_access` and `module_runtime` never include tool entries, preventing policy shadowing.

## 4. Multi-Layer Write Protection

Every mutating tool requires all five gates simultaneously:

1. Human approval (`approval: { required: true, approve_all: true }`) and MCP scopes `[state.read, state.write]`.
2. Authenticated caller with component `ACCESS.WRITE` on the target Intercom connection.
3. Admin-configured `access_mode == "read_write"` in `private_context`.
4. Explicit `confirm: true` in tool input arguments.
5. Strict input validation (`opt_string`, strict ID patterns, and integer range checks) that rejects malformed or whitespace-only optional strings instead of silently ignoring them.
