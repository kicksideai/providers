<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# DocuSign Connector Security and Safety Model

`kickside/docusign` enforces defense-in-depth across identity, trust boundaries, outbound transport, write approvals, recipient domains, and webhook cryptography.

## 1. Zero Trust in `public_meta`

Component public metadata (`component.set_meta`) only requires component `WRITE` access rather than administrator privileges. Therefore, `kickside/docusign` **never** reads `provider`, `connection_state`, `account_id`, `base_uri`, `environment`, `access_mode`, `allowed_recipient_domains`, `timeout_seconds`, or `connect_hmac_key` from `public_meta`:

- Every call verifies the component's authoritative `impl_id` through `kickside.component:component_service:get_access_context`.
- Manual connections read all configuration and credentials strictly from encrypted `private_context` via `component.get_runtime_context`.
- OAuth connections verify `opened:get_info({})` (`info.provider == "docusign"` for Production or `"docusign-demo"` for Developer Demo, rejecting `needs_reauth`/`disabled` on API calls while permitting `needs_reauth` on secret-isolated webhook HMAC verification and still rejecting `disabled`) and read workspace defaults strictly from `kickside.settings:settings:get_namespace`, failing closed with retryable `UNAVAILABLE` if settings cannot be read.
- Foreign components or non-DocuSign OAuth connections are rejected cleanly as `NOT_FOUND`.

## 2. Role-Tiered Capabilities and Write Guardrails

Capabilities are split across three exact-ID `intent: tool_access` policies (`reader_tools`, `sender_tools`, `operator_tools`), three matching agent traits (`docusign_reader`, `docusign_sender`, `docusign_operator`), and three matching MCP presets (`preset.reader`, `preset.sender`, `preset.operator`):

- **DocuSign Reader** — 7 read-only tools (`docusign_get_account`, `docusign_list_templates`, `docusign_get_template`, `docusign_list_envelopes`, `docusign_get_envelope`, `docusign_list_recipients`, `docusign_list_documents`) requiring `state.read`.
- **DocuSign Sender** — Read tools plus approval-gated `docusign_create_envelope_from_template`, `docusign_send_draft_envelope`, and `docusign_resend_envelope` (no void capability).
- **DocuSign Operator** — Full read and sender capabilities plus approval-gated `docusign_void_envelope` (requires explicit `voided_reason`).

All four write tools enforce:

1. Human approval (`approval: { required: true, approve_all: true }`) and `[state.read, state.write]` MCP scopes.
2. Component `ACCESS.WRITE` permission and `access_mode == "read_write"`.
3. Explicit `confirm: true` in the request payload.
4. Strict recipient email syntax validation (rejecting CR/LF, commas, semicolons, whitespace, and control characters) and `allowed_recipient_domains` verification **before** any outbound HTTP call.

## 3. Outbound Transport, SSRF Protection, and Redaction

- **Policy-level egress pinning:** Outbound HTTP functions attach `provider_http_egress_policy` pinned to `^https://(account(-d)?\.docusign\.com(:443)?/oauth/userinfo|(demo|[a-z0-9-]+)\.docusign\.net(:443)?/restapi/v2\.1/accounts/)`, along with `deny_private_http`, `deny_plain_http`, and `deny_metadata_http`.
- **URL guard:** `url_guard` enforces RFC 3986 authority splitting, strict HTTPS port `443`, non-canonical IPv4 and RFC 4291 / 6to4 / Teredo / SIIT / NAT64 IPv6 rejection, cloud metadata host rejection, and path-traversal refusal.
- **Response integrity:** `api.lua` caps response bodies at 10 MiB, clamps timeouts to caller deadlines, refuses all `3xx` redirects, enforces `response.url` same-origin and exact path parity, suppresses upstream `5xx` bodies completely (`[5xx response body redacted]`), fails closed on malformed `2xx` JSON, and wraps requests in `kickside.connection:capacity_http.wrap` honoring `Retry-After` and `X-RateLimit-Reset`.
- **Secret isolation:** `verify_webhook_signature` attaches secret-read policies only and carries **zero** outbound HTTP egress policies. `normalize_webhook_payload` and `lifecycle.lua` (`get_status`, `delete`) carry zero secret or HTTP policies.
