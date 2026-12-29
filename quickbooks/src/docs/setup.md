<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# QuickBooks Online Setup and OAuth2 Credentials

Connect a QuickBooks Online company to KickSide via canonical Intuit OAuth 2.0 (`kickside.quickbooks.oauth:provider`) or a short-lived access-token connection for sandbox testing. Production connections communicate strictly with `https://quickbooks.api.intuit.com/v3/company/<realm_id>/` and Sandbox connections with `https://sandbox-quickbooks.api.intuit.com/v3/company/<realm_id>/`.

## Recommended: Intuit OAuth 2.0 (Persisted Refresh & Rotation)

Intuit OAuth 2.0 access tokens expire after 60 minutes and Intuit rotates refresh tokens. Production companies MUST connect through `kickside.quickbooks.oauth:provider` so `kickside/oauth` owns persisted token storage, generation-guarded refresh-token rotation, automatic single-retry recovery on HTTP 401 (`get_access_token({ rejected_access_token = ... })`), and `needs_reauth` state transitions.

1. Create an app in the Intuit Developer Portal with the `com.intuit.quickbooks.accounting` scope and add your KickSide OAuth callback URL.
2. In **Settings → QuickBooks Online**, configure your Intuit OAuth 2.0 application credentials and admin-controlled workspace settings (every field is validated on save):
   - **Client ID (`client_id`, secret, admin-only)** and **Client Secret (`client_secret`, secret, admin-only)** (used by `kickside/oauth` with HTTP Basic authentication against `https://oauth.platform.intuit.com/oauth2/v1/tokens/bearer`).
   - **Default Company ID (`realm_id`, 4–32 decimal digits):** Validated by `kickside.quickbooks.oauth:validate_realm_id`. Used for OAuth 2.0 connections unless a connection carries its own `realm_id` in protected `private_context`.
   - **Environment (`environment`, default `production`):** `production` or `sandbox` (validated by `kickside.quickbooks.oauth:validate_environment`).
   - **API Minor Version (`minor_version`, default `75`):** Sent as `minorversion` on Accounting API v3 calls (validated by `kickside.quickbooks.oauth:validate_minor_version`).
   - **Access Mode (`access_mode`, default `read_only`):** Keep `read_only` for reporting and sync sources; switch to `read_write` only when enabling approval-gated bookkeeping writes or the customer sink (validated by `kickside.quickbooks.oauth:validate_access_mode`).
   - **Max Write Amount Cap (`max_invoice_amount`, optional):** Positive decimal string (for example, `5000.00`) enforced on invoice creation and payment recording (validated by `kickside.quickbooks.oauth:validate_max_invoice_amount`).
   - **Request Timeout (`timeout_seconds`, default `30`):** Integer string between `5` and `120` seconds (validated by `kickside.quickbooks.oauth:validate_timeout_seconds`; invalid values fail closed).
3. In **Connections → QuickBooks Online**, click **Connect** to complete OAuth 2.0 authorization.

## Security Boundary: `private_context` & Admin Settings Only (Never `public_meta`)

All connection routing and financial guardrails (`realm_id`, `environment`, `minor_version`, `access_mode`, `max_invoice_amount`, `timeout_seconds`) are read EXCLUSIVELY from protected `private_context` (guarded by `read_access: admin` / `create_policy`) and admin-only `kickside.settings:settings` (`kickside.quickbooks.oauth`). User-writable `public_meta` (modifiable via `component.set_meta` by non-admin `ACCESS.WRITE` users) is NEVER trusted and is completely ignored for guardrails and `realm_id`.

Because Intuit delivers `realmId` as an OAuth callback query parameter (`?code=...&state=...&realmId=...`) and `kickside/oauth >= 0.1.54` does not yet persist callback `realmId` into `private_context` automatically:

- **Single-company OAuth workspaces** configure `realm_id` and guardrails once in **Settings → QuickBooks Online**. Workspace settings reads fail closed with `UNAVAILABLE` if the settings service cannot be read so `max_invoice_amount`, `environment`, and `access_mode` can never silently fall open.
- **Multi-company deployments** should use per-company access-token connections (where each connection isolates `realm_id`, `environment`, `access_mode`, and `max_invoice_amount` in its own protected `private_context`) until `kickside/oauth` persists Intuit's callback `realmId` in `private_context` per connection automatically.

## Manual Access-Token Connection (Sandbox / Externally Managed Tokens)

For sandboxes or externally refreshed tokens, **Connections → QuickBooks Online (access token)** accepts `realm_id`, `environment`, `access_token` (stored encrypted with `read_access: admin`), `minor_version`, `access_mode`, `max_invoice_amount`, and `timeout_seconds`. Manual access-token connections never attempt unpersisted in-memory refresh.

## Verifying Connectivity and Discovery

- **Test Connection (`test_connection`)** calls `GET /v3/company/<realm_id>/companyinfo/<realm_id>?minorversion=<minor_version>` and returns the company name, legal name, country, environment, minor version, and access mode.
- **Resource Discovery (`discover_resources`)** paginates directly over QuickBooks Chart of Accounts (`qbo_account`) and Customers (`qbo_customer`) using native QBO `STARTPOSITION`/`MAXRESULTS` cursors (`a=<pos>`, `c=<pos>`) and pushes `q` substring filters upstream via `LIKE`.
