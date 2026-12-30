<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# Zoom Setup, Granular OAuth 2.0, and Connection Configuration

The `kickside/zoom` module connects KickSide to the Zoom REST API v2 for Meetings, Cloud Recordings and Transcript metadata, Users, Webinars, and secret-isolated Webhook verification.

## Choosing an Authentication Mode

### Option 1: Zoom OAuth 2.0 with PKCE S256 (Recommended)

Use `kickside.zoom.oauth:provider` for production workspaces. KickSide delegates authorization and refresh-token rotation to `kickside/oauth` with:

- Authorization endpoint: `https://zoom.us/oauth/authorize`
- Token endpoint: `https://zoom.us/oauth/token`
- PKCE: enabled with `S256`
- Client authentication: `client_secret_basic` with `form` body encoding

Configure the Zoom Marketplace OAuth app credentials in **Settings -> Integrations -> Zoom** (`kickside.zoom.oauth` namespace):

- `client_id` (secret, admin-only read): Zoom OAuth Client ID (or `ZOOM_CLIENT_ID` env var).
- `client_secret` (secret, admin-only read): Zoom OAuth Client Secret (or `ZOOM_CLIENT_SECRET` env var).
- `webhook_secret_token` (secret, admin-only read): optional Zoom App Secret Token used exclusively by zero-egress webhook verification handlers.
- `access_mode` (policy, default `read_only`): set to `read_write` only when approval-gated scheduling or the meeting sink is needed.
- `allowed_host_domains` (policy, optional): comma-separated email domains (for example `acme.com, partner.org`) permitted for hosts, alternative hosts, and registrants on writes.
- `default_user_id` (policy, default `me`): default Zoom `userId` (`me`, Zoom user ID, or email address) when a request omits `user_id`.
- `timeout_seconds` (policy, default `30`): HTTP timeout integer string in `5..120`.

### Required Zoom Granular Scopes

Zoom enforces modern granular scopes on new Marketplace apps. Default user-level read scopes requested by `kickside.zoom.oauth:provider`:

- `user:read:user`
- `meeting:read:list_meetings`
- `meeting:read:meeting`
- `meeting:read:list_past_participants`
- `cloud_recording:read:list_user_recordings`
- `cloud_recording:read:list_recording_files`
- `webinar:read:list_webinars`

Optional account-level scope for listing all workspace users (`GET /v2/users`, `zoom_list_users`, `zoom_users` source):

- `user:read:list_users:admin` (Zoom has no user-level `user:read:list_users` scope; when omitted on user-managed OAuth tokens, `discover_resources` automatically falls back to `GET /v2/users/me` plus upcoming meetings).

Optional write scopes available when enabling `read_write` scheduling workflows:

- `meeting:write:meeting`
- `meeting:update:meeting`
- `meeting:delete:meeting`
- `meeting:write:registrant`

For account-level or Server-to-Server OAuth apps accessing resources across multiple users in a Zoom workspace, configure the corresponding `:admin` granular scope variants in the Zoom App Marketplace (for example `user:read:user:admin`, `user:read:list_users:admin`, `meeting:read:list_meetings:admin`, `meeting:read:meeting:admin`, `meeting:read:list_past_participants:admin`, `cloud_recording:read:list_user_recordings:admin`, `cloud_recording:read:list_recording_files:admin`, `webinar:read:list_webinars:admin`, and write `:admin` variants such as `meeting:write:meeting:admin`, `meeting:update:meeting:admin`, `meeting:delete:meeting:admin`, `meeting:write:registrant:admin`).

### Option 2: Manual Access-Token Connection

Use `kickside.zoom.connection:connection` when authenticating with an externally managed OAuth or Server-to-Server Bearer access token. Credentials (`access_token` and optional `webhook_secret_token`) are encrypted as `secret_fields` in admin-protected `private_context`.

## Verifying Connectivity

Run `test_connection` on the connection component to invoke `GET /v2/users/me` and confirm token validity, account identity, active `access_mode`, and `default_user_id`. Run `discover_resources` to enumerate selectable Zoom users and upcoming meetings.
