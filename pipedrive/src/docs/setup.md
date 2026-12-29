<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Pipedrive Connector Setup and Workspace Settings

`kickside/pipedrive` connects KickSide to the Pipedrive CRM REST API v2 (plus v1 for notes and users) using either OAuth 2.0 (recommended for automatic token refresh) or a personal API token sent via the `x-api-token` header.

## 1. OAuth 2.0 Setup (Recommended)

1. Open the Pipedrive Developer Hub and create a new OAuth 2.0 application.
2. Add your KickSide OAuth callback URL to the application's redirect URIs.
3. Configure the **Client ID** and **Client Secret** in KickSide **Settings -> Integrations -> Pipedrive** (or supply `PIPEDRIVE_CLIENT_ID` and `PIPEDRIVE_CLIENT_SECRET` via environment storage).
4. KickSide authorizes against `https://oauth.pipedrive.com/oauth/authorize` and exchanges/refreshes tokens at `https://oauth.pipedrive.com/oauth/token` using HTTP Basic client authentication (`client_secret_basic`), form-encoded token bodies, space-separated scopes, and `api_domain` capture:
   - `base` — basic account settings, currencies, and `/api/v1/users/me` profile.
   - `deals:full` — read, create, and update deals, pipelines, stages, and deal notes (read-only alternative `deals:read` is also available).
   - `contacts:full` — read, create, and update persons, organizations, and contact notes (read-only alternative `contacts:read` is also available).
   - `activities:full` — read, create, and update activities (read-only alternative `activities:read` is also available).
   - `users:read` — read Pipedrive account users via `/api/v1/users`.
   - `search:read` — global CRM search via `/api/v2/itemSearch`.

## 2. Admin-Validated Workspace Settings

All workspace-level Pipedrive settings live in namespace `kickside.pipedrive.oauth` with server-side validators (`validate_func`). Secret settings declare `read_access: admin` so regular tools, sources, sinks, and HTTP handlers never read them:

- `client_id` (secret, `read_access: admin`) — Pipedrive OAuth 2.0 application client ID.
- `client_secret` (secret, `read_access: admin`) — Pipedrive OAuth 2.0 application client secret.
- `access_mode` (string, default `read_only`) — workspace-level ceiling (`read_only` or `read_write`). Workspace `read_only` always wins over connection settings.
- `allowed_pipeline_ids` (string, default empty) — optional comma-separated list of positive integer pipeline IDs permitted for deal mutations (e.g. `1, 2`). Intersected with connection allowlists.
- `max_deal_value` (string, default empty) — optional positive monetary cap applied before deal creation or deal updates.
- `timeout_seconds` (string, default `30`) — integer timeout between `5` and `120` seconds (no silent clamping).
- `webhook_secret` (secret, `read_access: admin`, default empty) — optional Pipedrive Webhooks v2 HTTP Basic auth credentials (`user:password`) or shared webhook secret read exclusively by zero-egress `verify_webhook_request`.

## 3. Personal API Token Connections

For service accounts or single-tenant setups, create a **Pipedrive (API Token)** connection (`kickside.pipedrive.connection:connection`):

- `api_token` (required, encrypted in `secret_fields`) — personal API token sent exclusively via the `x-api-token` HTTP header (never in URL query strings).
- `company_domain` (optional) — company subdomain such as `mycompany` (resolves to `https://mycompany.pipedrive.com`). Defaults to `https://api.pipedrive.com`.
- `access_mode` (optional, default `read_only`) — `read_only` or `read_write`.
- `allowed_pipeline_ids` (optional) — comma-separated list of positive integer pipeline IDs.
- `max_deal_value` (optional) — connection-specific deal value ceiling.
- `webhook_secret` (optional, advanced, encrypted in `secret_fields`) — connection-specific webhook Basic auth credentials or shared secret.
- `timeout_seconds` (optional, advanced, default `30`) — integer between `5` and `120`.
