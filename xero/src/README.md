<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/xero

Connect your Xero organisation to KickSide for accounting inspection, financial reporting, approval-gated bookkeeping mutations, webhook verification, and automated ledger synchronization.

## What this module provides

- **OAuth 2.0 Provider (`kickside.xero.oauth:provider`):** Standard Xero OAuth 2.0 authorization with PKCE (`S256`) and HTTP Basic client authentication using Xero's current least-privilege granular scopes (`offline_access`, `accounting.invoices`, `accounting.payments`, `accounting.contacts`, `accounting.settings.read`, `accounting.reports.profitandloss.read`, `accounting.reports.balancesheet.read`, `accounting.reports.trialbalance.read`), plus admin-only validated workspace settings (`access_mode`, `max_invoice_amount`, `timeout_seconds`, `default_tenant_id`, `webhook_key`).
- **Access-Token Connection (`kickside.xero.connection:connection`):** Direct connection binding storing `access_token` and optional `webhook_key` in encrypted private component context (`read_access: admin`).
- **Typed Client Contract (`kickside.xero:client`):** Exposes 9 read methods (`get_organisation`, `list_tenants`, `list_accounts`, `list_contacts`, `get_contact`, `list_invoices`, `get_invoice`, `list_payments`, `get_report`), 5 write methods (`create_contact`, `update_contact`, `create_invoice`, `update_invoice_status`, `record_payment`), and constant-time HMAC-SHA256 `verify_webhook_signature`.
- **Agent Capabilities & MCP Presets (`kickside.xero.traits`):**
  - `xero_reader` / `preset.reader` — 9 read-only accounting and reporting tools (`state.read`).
  - `xero_bookkeeper` / `preset.bookkeeper` — 9 read tools plus approval-gated contact management and invoice creation (`XeroCreateContact`, `XeroUpdateContact`, `XeroCreateInvoice`).
  - `xero_operator` / `preset.operator` — full read access plus all 5 approval-gated bookkeeping and payment tools including `XeroUpdateInvoiceStatus` and `XeroRecordPayment`.
- **Automation Sources & Writable Sink (`kickside.xero.source`, `kickside.xero.sink`):** Pullable `xero_invoices`, `xero_contacts`, and `xero_payments` sources (`kickside.data:pullable` with `reconcile.pull_keys`), plus the `xero_contact` writable sink (`kickside.data:writable`).
- **Embedded Documentation (`kickside.xero.docs`):** Guides under `connectors/xero/` covering OAuth setup, safety guardrails, accounting syncs, and webhook verification.

## Security guarantees

- **Admin-only policy trust boundary:** `access_mode`, `max_invoice_amount`, `timeout_seconds`, `tenant_id`, and `webhook_key` are read exclusively from encrypted `private_context` and admin-only `kickside.settings:settings` (never from user-writable `public_meta`), failing closed with retryable `UNAVAILABLE` if settings cannot be read.
- **Pinned HTTPS:443 egress:** Outbound HTTP requests are pinned strictly to `https://api.xero.com` (`/connections` and `/api.xro/2.0/`) via `url_guard` and `provider_http_egress_policy`, with private IP, plain HTTP, metadata IP, redirect, and 5xx body suppression guards.
- **Exact-ID least-privilege policies:** `module_access`, `module_runtime`, `reader_tools`, `bookkeeper_tools`, and `operator_tools` enumerate exact entry IDs with zero `*` wildcards and zero tool shadowing.
