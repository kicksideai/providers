<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Xero Safety Model, Financial Caps, and Transport Guardrails

`kickside/xero` is designed around fail-closed financial controls, strict policy trust boundaries, and pinned outbound transport security.

## 1. Admin-Only Policy Trust Boundary and Secret Isolation

Component `public_meta` is writable by any principal holding `ACCESS.WRITE` via `component.set_meta`, which does not require administrator privileges. Accordingly:

- `access_mode`, `max_invoice_amount`, `timeout_seconds`, `tenant_id`, and `webhook_key` are NEVER read from `public_meta`.
- Non-secret workspace guardrails (`access_mode`, `max_invoice_amount`, `timeout_seconds`, `default_tenant_id`) are admin-writable via `kickside.settings:settings` and readable at runtime via least-privilege `settings_read` (which never grants `kickside.settings.api:list_settings.endpoint` or admin secret reads).
- Secret settings (`client_id`, `client_secret`, `webhook_key`) declare `read_access: admin`. Only secret-isolated `verify_webhook_signature` (which has zero outbound HTTP policies) attaches `settings_admin_read`; tools, HTTP handlers, sources, and the contact sink never receive `settings_admin_read` or `webhook_key`.
- OAuth connections always validate authoritative `provider == "xero"` and active `connection_state` via `oauth_conn:get_info({})` (backed by `kickside_oauth_connections`), blocking cross-provider token confusion as well as `needs_reauth` and `disabled` connections before any token fetch or HTTP call.
- If `kickside.settings:settings` cannot be opened or read, every Xero operation fails closed with retryable `errors.UNAVAILABLE` rather than falling back to permissive defaults.

## 2. Role-Tiered Capabilities and Approval Gates

Tool access is split across three exact-ID `intent: tool_access` security policies with zero `*` wildcards and zero shadowing in `module_access`:

- `xero_reader` / `preset.reader` (`reader_tools`) — 9 read-only tools (`state.read`): `XeroGetOrganisation`, `XeroListTenants`, `XeroListAccounts`, `XeroListContacts`, `XeroGetContact`, `XeroListInvoices`, `XeroGetInvoice`, `XeroListPayments`, and `XeroGetReport`.
- `xero_bookkeeper` / `preset.bookkeeper` (`bookkeeper_tools`) — all 9 read tools plus approval-gated contact and invoice creation (`XeroCreateContact`, `XeroUpdateContact`, `XeroCreateInvoice`).
- `xero_operator` / `preset.operator` (`operator_tools`) — all 9 read tools plus all 5 approval-gated write tools, adding `XeroUpdateInvoiceStatus` and `XeroRecordPayment`.

Every mutating tool enforces all five gates before dispatching to Xero:

- Human-in-the-loop approval (`approval: { required: true, approve_all: true }`) and MCP `state.write` scope.
- Component `ACCESS.WRITE` ACL check on the bound connection.
- Resolved `access_mode == "read_write"` (default is `read_only`).
- Explicit `confirm: true` argument in the tool payload.
- Pre-dispatch `max_invoice_amount` verification:
  - `XeroCreateInvoice` verifies every line item has `quantity > 0`, `unit_amount >= 0`, and that any explicit `line_amount` matches `quantity * unit_amount` within `0.01` before summing and comparing against `max_invoice_amount`. In `Inclusive` mode, `tax_amount` is already included in the line total (and nonsensical `tax_amount > line_amount` is rejected). In `Exclusive` mode (the default) Xero adds default tax to lines without `tax_amount`, so an `AUTHORISED` or `SUBMITTED` invoice with such a line is refused; a `DRAFT` is checked against the pre-tax subtotal and again against `Total` on authorisation.
  - `XeroUpdateInvoiceStatus` fetches the existing invoice before allowing `SUBMITTED` or `AUTHORISED` transitions whenever `max_invoice_amount` is set and refuses if `Total > max_invoice_amount`.
  - `XeroRecordPayment` verifies `amount <= max_invoice_amount` before contacting Xero.

## 3. Transport Hardening and SSRF Defenses

Every outbound HTTP entrypoint attaches `provider_http_egress_policy`, `deny_private_http`, `deny_plain_http`, and `deny_metadata_http`:

- **Pinned origin and paths:** Outbound requests are pinned to `https://api.xero.com` (port `443`) on `/connections` and `/api.xro/2.0/` only.
- **IPv4/IPv6 and metadata blocking:** `url_guard` splits authorities strictly by RFC 3986 (`^([^/%?#]+)(.*)$`) and blocks non-canonical IPv4 literals (decimal, octal, hex, shorthand), RFC 4291 / 6to4 / Teredo / SIIT / NAT64 / ULA / link-local IPv6 addresses, and cloud metadata endpoints.
- **Response integrity:** All `3xx` redirects are refused, `response.url` is verified for exact same-origin and path parity, response bodies are capped at 10 MiB, malformed `2xx` JSON fails closed, and `5xx` bodies are fully suppressed.
- **Rate limiting and single 401 refresh:** Requests are wrapped with `kickside.connection:capacity_http` (honoring `Retry-After`, `X-MinLimit-Remaining`, and `X-DayLimit-Remaining`) and perform at most one OAuth refresh retry on HTTP `401` via `get_access_token({ rejected_access_token })`.
- **Lifecycle and webhook isolation:** `get_status` and `delete` live in pure `lifecycle.lua` with zero secret or HTTP policies; `verify_webhook_signature` lives in secret-isolated `webhook.lua` with zero outbound HTTP policies.
