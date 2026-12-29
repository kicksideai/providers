<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/xero

Xero Accounting API v2.0 connector for KickSide with OAuth 2.0 (PKCE + Basic client credentials) and manual access-token connections, automatic or explicit tenant resolution (`xero-tenant-id`), admin-validated financial guardrails (`access_mode`, `max_invoice_amount`, `timeout_seconds`, `default_tenant_id`, `webhook_key`), 14 curated agent/MCP tools, constant-time HMAC-SHA256 webhook verification, 3 pullable accounting sources, and a writable contact sink.

## Features

- **OAuth 2.0 & Manual Connections:** Supports both `kickside.xero.oauth:provider` (`login.xero.com` / `identity.xero.com`, using Xero's current granular accounting and per-report scopes) and `kickside.xero.connection:connection` (manual access-token connections with `read_access: admin` and encrypted `secret_fields`).
- **Strict Tenant Isolation:** Resolves `xero-tenant-id` from `private_context.tenant_id`, admin workspace setting `default_tenant_id`, or single-tenant discovery via `GET https://api.xero.com/connections` (failing closed when ambiguous).
- **Financial Guardrails:** Mutating tools require human approval (`approval: { required: true, approve_all: true }`), `ACCESS.WRITE`, `access_mode == "read_write"`, explicit `confirm: true`, and pre-dispatch `max_invoice_amount` verification (including line-item `quantity * unit_amount` vs `line_amount` parity checks).
- **Data Sync & Automations:** Pullable `xero_invoices`, `xero_contacts`, and `xero_payments` sources (`If-Modified-Since` + bounded deterministic same-second watermark tie tracking + `reconcile.pull_keys`), plus the `xero_contact` writable sink with strict cross-tenant `dest_ref` enforcement.
- **Webhook Security:** Secret-isolated `verify_webhook_signature` on `kickside.xero:client` using constant-time HMAC-SHA256 base64 comparison (`crypto.constant_time_compare`) with zero outbound HTTP policies.

## Local Verification

```bash
make -C xero lockrefresh
make -C xero lint
make -C xero test
make -C xero test-pg
```
