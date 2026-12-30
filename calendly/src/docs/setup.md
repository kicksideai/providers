<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Calendly Setup, OAuth 2.0 PKCE, and Personal Access Tokens

This guide explains how to connect Calendly REST API v2 to KickSide using either **OAuth 2.0 with PKCE (`S256`)** (recommended for production multi-user and team scheduling) or a **Personal Access Token** (for internal service accounts or rapid testing).

## Option 1: Calendly OAuth 2.0 (Recommended)

Calendly OAuth 2.0 uses `https://auth.calendly.com/oauth/authorize` and `https://auth.calendly.com/oauth/token` with HTTP Basic client authentication (`client_secret_basic`), form-encoded token exchange, and mandatory PKCE (`S256`). KickSide manages access token refresh and refresh-token rotation inside `kickside/oauth`.

### 1. Create a Calendly OAuth Application

1. Open the Calendly Developer Portal and register a new OAuth 2.0 application.
2. Add your KickSide OAuth callback URL as a Redirect URI.
3. Configure the required granular permissions directly in the Calendly Developer Portal (Calendly applies app permissions configured in the developer console rather than passing dynamic query-string scopes).
4. Copy the generated **Client ID** and **Client Secret**.

### 2. Configure Workspace Settings

In KickSide Workspace Settings under **Integrations -> Calendly** (`kickside.calendly.oauth`), configure:

- `client_id` (admin-only secret, or `CALENDLY_CLIENT_ID` env variable): Calendly OAuth application Client ID.
- `client_secret` (admin-only secret, or `CALENDLY_CLIENT_SECRET` env variable): Calendly OAuth application Client Secret.
- `webhook_signing_key` (admin-only workspace setting): Optional webhook signing key stored in KickSide workspace settings and consumed exclusively by `verify_webhook_signature` for OAuth connections (manual Personal Access Token connections store their own `webhook_signing_key` in admin-protected `private_context`).
- `access_mode` (default `read_only`): Controls whether OAuth connections allow mutating operations (`read_only` or `read_write`).
- `default_organization_uri` (optional): Default Calendly organization URI (`https://api.calendly.com/organizations/<uuid>`) for event type, scheduled event, and membership queries (requires an admin or owner). Without it, event types and events are those of the connected user.
- `allowed_invitee_domains` (optional): Comma-separated lowercase domains (for example `acme.com,partner.org`) used as a caller-side pre-flight lead-qualification check before generating single-use scheduling links (Calendly single-use booking URLs are bearer links and are not email-bound by Calendly itself).
- `timeout_seconds` (default `30`): HTTP request timeout strictly between `5` and `120` seconds.

### 3. Authorize the Connection

Create a connection using **Calendly** (`kickside.calendly.oauth:provider`), complete the Calendly consent screen, and run **Test Connection** to verify `GET /users/me`.

## Option 2: Personal Access Token Connection

Create a **Calendly (Personal Access Token)** connection (`kickside.calendly.connection:connection`) and provide:

- `access_token` (required, encrypted in admin-protected `private_context`): Your Calendly API v2 Personal Access Token.
- `webhook_signing_key` (optional, encrypted in admin-protected `private_context`): Subscription signing key for `Calendly-Webhook-Signature` validation.
- `default_organization_uri` (optional): Strict `https://api.calendly.com/organizations/<uuid>` default scope.
- `access_mode` (default `read_only`): Select `read_only` or `read_write`.
- `allowed_invitee_domains` (optional): Comma-separated lowercase domain allowlist applied as a caller-side pre-flight check for lead qualification (Calendly does not email-bind the resulting single-use booking URL).
- `timeout_seconds` (default `30`): Integer string between `5` and `120`.
