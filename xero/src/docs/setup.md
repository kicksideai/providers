<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Xero Connector Setup and Tenant Configuration

`kickside/xero` connects KickSide to the Xero Accounting API v2.0 (`https://api.xero.com/api.xro/2.0/`) using either OAuth 2.0 (recommended for automatic token refresh) or a direct access-token connection.

## 1. OAuth 2.0 Setup (Recommended)

1. Open the Xero Developer Portal and create a **Web app** with OAuth 2.0 enabled.
2. Add your KickSide OAuth callback URL to the app's redirect URIs.
3. Copy the **Client ID** and **Client Secret** into KickSide **Settings → Integrations → Xero** (or set `XERO_CLIENT_ID` and `XERO_CLIENT_SECRET` in environment storage).
4. KickSide requests Xero's current granular OAuth 2.0 scopes with PKCE (`S256`) and HTTP Basic client authentication (`client_secret_basic`, form-encoded token body):
   - `offline_access` — enables automatic background refresh of access tokens.
   - `accounting.invoices` — read, create, and update sales invoices and bills (read-only alternative `accounting.invoices.read` is also available).
   - `accounting.payments` — read and record invoice payments (read-only alternative `accounting.payments.read` is also available).
   - `accounting.contacts` — read, create, and update customers and suppliers (read-only alternative `accounting.contacts.read` is also available).
   - `accounting.settings.read` — read-only access to organisation details and Chart of Accounts (`accounting.settings` is also available if write access is required).
   - `accounting.reports.profitandloss.read` — read Profit and Loss reports.
   - `accounting.reports.balancesheet.read` — read Balance Sheet reports.
   - `accounting.reports.trialbalance.read` — read Trial Balance reports.

## 2. Admin-Validated Workspace Settings

All workspace-level Xero settings live in namespace `kickside.xero.oauth` with admin-only writes and explicit server-side validators (`validate_func`). Secret settings (`client_id`, `client_secret`, `webhook_key`) additionally declare `read_access: admin` so regular tools, sources, sinks, and HTTP handlers never have access to them:

- `client_id` (secret, `read_access: admin`) — Xero OAuth 2.0 client ID.
- `client_secret` (secret, `read_access: admin`) — Xero OAuth 2.0 client secret.
- `access_mode` (string, default `read_only`) — accepts only `read_only` or `read_write`. Acts as a tighten-only workspace ceiling: setting workspace `access_mode` to `read_only` enforces read-only across all Xero connections even if a connection specifies `read_write`.
- `max_invoice_amount` (string, default empty) — optional positive decimal cap applied to invoice creation, invoice authorization/submission, and recorded payments.
- `timeout_seconds` (string, default `30`) — integer timeout between `5` and `120` seconds (no silent clamping).
- `default_tenant_id` (string, default empty) — optional Xero Tenant UUID selected when an OAuth connection authorizes multiple organisations.
- `webhook_key` (secret, `read_access: admin`, default empty) — optional Xero webhook signing key for constant-time HMAC-SHA256 verification (read exclusively by secret-isolated `verify_webhook_signature`).

## 3. Manual Access-Token Connections

For short-lived testing or externally managed tokens, create a **Xero (Access Token)** connection (`kickside.xero.connection:connection`):

- `access_token` (required, encrypted in `secret_fields`) — Xero Bearer access token.
- `tenant_id` (optional) — explicit Xero Organisation Tenant UUID.
- `access_mode` (optional, default `read_only`) — `read_only` or `read_write`.
- `max_invoice_amount` (optional) — connection-specific amount cap (when both connection and workspace caps exist, the stricter cap wins).
- `webhook_key` (optional, advanced, encrypted in `secret_fields`) — connection-specific webhook signing key.
- `timeout_seconds` (optional, advanced, default `30`) — integer between `5` and `120`.

## 4. Xero Tenant Resolution (`xero-tenant-id`)

Every Xero Accounting API v2.0 request requires a `xero-tenant-id` header. KickSide resolves it in strict precedence order:

1. Connection `private_context.tenant_id` (validated UUID).
2. Admin workspace setting `kickside.xero.oauth:default_tenant_id` (validated UUID).
3. Automatic discovery via `GET https://api.xero.com/connections`:
   - Exactly one authorized tenant: selects that tenant automatically.
   - Zero tenants: fails closed with `NOT_FOUND`.
   - Multiple tenants: fails closed with `INVALID` so requests never execute against an ambiguous organisation. Call `XeroListTenants` to inspect authorized tenant UUIDs and configure `tenant_id` or `default_tenant_id`.
