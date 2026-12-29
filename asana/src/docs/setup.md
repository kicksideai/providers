<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Asana Connector Setup and Workspace Configuration

`kickside/asana` connects KickSide to the Asana REST API v1.0 (`https://app.asana.com/api/1.0/`) using either OAuth 2.0 (recommended for automatic token refresh) or a Personal Access Token (PAT).

## 1. OAuth 2.0 Setup (Recommended)

1. Open the Asana Developer Console and create an application with OAuth 2.0 enabled.
2. Add your KickSide OAuth callback URL to the application redirect URIs.
3. Copy the **Client ID** and **Client Secret** into KickSide **Settings -> Integrations -> Asana** (or configure `ASANA_CLIENT_ID` and `ASANA_CLIENT_SECRET` in environment storage).
4. Enable Asana's current granular OAuth scopes in the Developer Console. KickSide authorizes against `https://app.asana.com/-/oauth_authorize` and exchanges tokens at `https://app.asana.com/-/oauth_token` using PKCE (`S256`) and form-encoded client credentials (`client_secret_post`):
   - `workspaces:read` — list and inspect workspaces visible to the user.
   - `projects:read` — list and inspect projects and project sections (`projects:write` is also available if needed).
   - `tasks:read` — read, list, and search tasks and subtasks.
   - `tasks:write` — create, update, and move tasks between projects and sections.
   - `stories:read` — read comments and activity stories on tasks.
   - `stories:write` — post comment stories on tasks.
   - `users:read` — read user profiles and workspace member directories.
   - `tags:read` — read tags in workspaces.

## 2. Admin-Validated Workspace Settings

All workspace-level Asana settings live in namespace `kickside.asana.oauth` with admin-only writes and explicit server-side validators (`validate_func`). Secret settings (`client_id`, `client_secret`, `webhook_secret`) declare `read_access: admin` so regular tools, sync sources, sinks, and HTTP handlers cannot read them:

- `client_id` (secret, `read_access: admin`) — Asana OAuth 2.0 client ID.
- `client_secret` (secret, `read_access: admin`) — Asana OAuth 2.0 client secret.
- `access_mode` (string, default `read_only`) — accepts `read_only` or `read_write`. Acts as a tighten-only ceiling: setting workspace `access_mode` to `read_only` enforces read-only across all Asana connections even if a connection specifies `read_write`.
- `default_workspace_gid` (string, default empty) — optional numeric Asana Workspace GID used when a connection has access to multiple workspaces.
- `allowed_workspace_gids` (string, default empty) — optional comma-separated allowlist of numeric Asana Workspace GIDs.
- `allowed_project_gids` (string, default empty) — optional comma-separated allowlist of numeric Asana Project GIDs.
- `timeout_seconds` (string, default `30`) — outbound HTTP timeout in seconds (integer between `5` and `120`, no silent clamping).
- `webhook_secret` (secret, `read_access: admin`, default empty) — optional Asana webhook secret obtained from the `X-Hook-Secret` handshake, read exclusively by zero-egress `verify_webhook_signature`.

## 3. Personal Access Token (PAT) Connections

For automation or dedicated service accounts, create an **Asana (Personal Access Token)** connection (`kickside.asana.connection:connection`):

- `access_token` (required, encrypted in `secret_fields`) — Asana Personal Access Token.
- `default_workspace_gid` (optional) — numeric Asana Workspace GID.
- `access_mode` (optional, default `read_only`) — `read_only` or `read_write` (cannot widen a `read_only` workspace ceiling).
- `allowed_workspace_gids` (optional) — comma-separated numeric workspace GIDs (intersected with workspace-level allowlists when both are set).
- `allowed_project_gids` (optional) — comma-separated numeric project GIDs (intersected with workspace-level allowlists when both are set).
- `webhook_secret` (optional, advanced, encrypted in `secret_fields`) — connection-specific Asana webhook signing secret.
- `timeout_seconds` (optional, advanced, default `30`) — integer between `5` and `120`.

## 4. Workspace GID Resolution

Workspace-scoped operations resolve `workspace_gid` in strict precedence order:

1. Explicit `workspace_gid` argument (validated numeric GID matching `^[0-9]+$`).
2. Connection `private_context.default_workspace_gid`.
3. Admin workspace setting `kickside.asana.oauth:default_workspace_gid`.
4. Single-workspace auto-discovery via `GET https://app.asana.com/api/1.0/workspaces` filtered by `allowed_workspace_gids`:
   - Exactly one permitted workspace: selects it automatically.
   - Zero permitted workspaces: fails closed with `NOT_FOUND`.
   - Multiple permitted workspaces: fails closed with `INVALID` so calls never target an ambiguous workspace.
