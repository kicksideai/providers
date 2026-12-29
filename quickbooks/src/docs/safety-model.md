<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# QuickBooks Online Safety Model, Query Guards, and Write Caps

Accounting systems carry direct financial risk. The `kickside/quickbooks` connector applies defense-in-depth across network egress, OAuth persistence, query construction, access control, monetary caps, optimistic concurrency, and human approval.

## Read-Only Default and Split Capabilities

- Connections default to `access_mode: read_only`. All 6 mutating operations and the writable customer sink reject execution server-side with `PERMISSION_DENIED` unless `access_mode == "read_write"` AND the caller holds `ACCESS.WRITE` on the connection component.
- Three progressive agent capabilities and matching MCP presets separate duties cleanly:
  - **QuickBooks Reader (`quickbooks_reader` / `preset.reader`)**: Strictly read-only access across company info, customers, invoices, payments, bills, chart of accounts, items, and allowlisted financial reports (`state.read`).
  - **QuickBooks Bookkeeper (`quickbooks_bookkeeper` / `preset.bookkeeper`)**: Adds approval-gated customer creation/updates, invoice creation/sending, and payment recording (`state.read`, `state.write`). Explicitly excludes invoice voiding.
  - **QuickBooks Operator (`quickbooks_operator` / `preset.operator`)**: Full superset adding approval-gated `qbo_void_invoice`.
- Exact-ID security policies (`module_access`, `module_runtime`, `reader_tools`, `bookkeeper_tools`, `operator_tools`) contain zero `*` wildcards and zero tool shadowing.

## Financial Write Guardrails

- **Protected guardrail source (never `public_meta`):** `realm_id`, `environment`, `minor_version`, `access_mode`, `max_invoice_amount`, and `timeout_seconds` are read exclusively from protected `private_context` and admin-only `kickside.settings:settings` (`kickside.quickbooks.oauth`). User-writable `public_meta` is never trusted for routing or policy enforcement.
- **Mandatory human approval and `confirm: true`:** Every write tool declares `approval: { required: true, approve_all: true }` and refuses execution unless `confirm: true` is explicitly supplied.
- **Monetary cap (`max_invoice_amount`):** When configured, `qbo_create_invoice` sums all positive finite line amounts (and verifies `qty * unit_price` consistency when both are supplied) and `qbo_record_payment` checks `total_amt` before sending any HTTP request; any amount exceeding `max_invoice_amount` is rejected with `INVALID`.
- **Optimistic concurrency (`SyncToken`):** `qbo_update_customer` and `qbo_void_invoice` require the current numeric `sync_token` so stale updates cannot silently overwrite concurrent bookkeeping edits. Empty strings on explicit update fields are rejected rather than silently dropped.
- **Email header hygiene:** `qbo_send_invoice` and customer email fields strictly validate email syntax and reject CR/LF control characters and multi-recipient delimiters.

## Injection-Safe QBO v3 Query Builder and Report Allowlist

- Agents and callers can never supply raw QuickBooks Query Language or SQL strings.
- `qbo_query` compiles queries strictly from allowlisted entities (`Customer`, `Invoice`, `Bill`, `Payment`, `Account`, `Item`, `Vendor`), top-level-only `SELECT` projections (rejecting dotted fields in `SELECT` that trigger QBO Fault `4000`), per-entity typed filterable fields, allowlisted operators (`=`, `>=`, `<=`, `>`, `<`, `LIKE`, and `IN` strictly for boolean `Active`), real calendar date validation, second-precision `WHERE` timestamps, decimal-safe numbers without scientific notation, backslash/single-quote escaping, and bounded `STARTPOSITION`/`MAXRESULTS`.
- `qbo_get_report` restricts reports strictly to `ProfitAndLoss`, `BalanceSheet`, `CashFlow`, `AgedReceivables`, and `AgedPayables`, validating calendar dates and `accounting_method` (`Accrual` or `Cash`).

## Network Egress, Persisted OAuth2, and Redaction

- Outbound HTTP functions attach all eight service-only policies (`secret_context_dispatch`, `secret_context_read`, `component_oauth_read`, `settings_read`, `provider_http_egress_policy`, `deny_private_http`, `deny_plain_http`, `deny_metadata_http`), strictly aligned with `url_guard` to `https://(sandbox-)?quickbooks.api.intuit.com(:443)?/v3/company/`. `settings_read` grants least-privilege `get_namespace` reads on non-secret workspace defaults without ever granting admin secret read access, `component_oauth_read` grants exact-ID actor-scoped OAuth contract opening plus authoritative `get_info` and `get_access_token` reads without ever trusting user-writable `public_meta` for OAuth `provider` or `connection_state`, and any settings read failure fails closed with `UNAVAILABLE`.
- OAuth 2.0 token storage, refresh-token rotation, and `needs_reauth` handling live exclusively in `kickside/oauth`; on HTTP 401 an OAuth connection invokes `get_access_token({ rejected_access_token = ... })` once rather than mutating ephemeral in-memory state.
- `url_guard` blocks private RFC1918 networks, loopback, CGNAT, cloud metadata hosts, octal/hex/shorthand/integer IPv4 encodings, private or malformed RFC 4291 IPv6 addresses, trailing dots, userinfo, fragments, path traversal, and HTTP 3xx or cross-origin redirects; secrets, Bearer/Basic/Authorization headers, JWTs, and raw upstream 5xx bodies are redacted completely.
