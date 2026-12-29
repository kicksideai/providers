<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# Figma Setup, OAuth 2.0 Scopes, and Personal Access Tokens

The `kickside/figma` module connects KickSide agents, MCP clients, and automation flows to the Figma REST API v1 for design inspection, frame/node extraction, component library syncing, image exports, and approval-gated design review comments.

## Authentication Modes

KickSide supports two Figma authentication modes. Choose OAuth 2.0 for team deployments with automatic token refresh, or a Personal Access Token (PAT) for scoped personal or service workflows.

### Mode 1: Figma OAuth 2.0 (Recommended)

1. Register an OAuth application in the Figma Developer Portal and configure KickSide's OAuth callback URL.
2. Provide your application credentials in KickSide Settings under **Integrations -> Figma** (or via host environment variables `FIGMA_CLIENT_ID` and `FIGMA_CLIENT_SECRET`):
   - `client_id` (admin-protected secret setting)
   - `client_secret` (admin-protected secret setting, sent with HTTP Basic authentication to `https://api.figma.com/v1/oauth/token`)
3. Optionally configure workspace defaults in **Integrations -> Figma**:
   - `access_mode`: `read_only` (default) or `read_write`
   - `default_team_id`: numeric Figma Team ID for discovery, team project listing, and team component sources
   - `allowed_file_keys`: comma-separated Figma file keys to scope all file reads, exports, comments, sources, and sink writes
   - `timeout_seconds`: integer string between `5` and `120` (default `30`)
   - `webhook_passcode`: optional admin-protected Figma Webhooks v2 passcode (max 100 characters)
4. Connect a Figma account via the **Figma** OAuth 2.0 provider (`kickside.figma.oauth:provider`).

OAuth connections send `Authorization: Bearer <access_token>` and perform a single persisted refresh retry on HTTP `401` through `kickside/oauth`.

#### Granular OAuth 2.0 Scopes

Figma deprecated broad legacy scopes such as `files:read`. KickSide requests modern granular scopes:

- `current_user:read` — verify the authenticated account via `GET /v1/me`
- `file_content:read` — read file trees, frames/nodes, and rendered image export URLs
- `file_metadata:read` — fetch lightweight file metadata via `GET /v1/files/{file_key}/meta`
- `file_comments:read` — inspect review comment threads
- `projects:read` — list team projects and project files (note: Figma plans to migrate v1 `projects:read` and `/v1/teams/:id/projects` toward the v2 `folders:read` API; keep an eye on Figma's deprecation timeline when upgrading scopes)
- `team_library_content:read` — list published design-system components for a team (`GET /v1/teams/{team_id}/components`)
- `library_assets:read` — read individual published component and style assets by key
- Optional scopes: `file_versions:read` (version history), `file_comments:write` (posting, reacting, and deleting comments), and `webhooks:read` (inspecting webhook subscriptions)

### Mode 2: Personal Access Token (PAT)

1. Generate a Personal Access Token (`figd_...`) in Figma under **Account Settings -> Security -> Personal access tokens** with only the granular scopes your workflow requires.
2. In KickSide, add a **Figma (Personal Access Token)** connection (`kickside.figma.connection:connection`) and supply:
   - `access_token`: stored encrypted in admin-protected `private_context` and sent exclusively via the `X-Figma-Token` header
   - Optional `default_team_id`, `access_mode` (defaults to `read_only`), `allowed_file_keys`, `webhook_passcode`, and `timeout_seconds`

## Verifying Connectivity and Discovering Resources

- Run `test_connection` to call `GET /v1/me` and confirm account identity, `auth_mode`, `access_mode`, and allowlist status.
- Run `discover_resources` to return the authenticated `figma_user` plus `figma_project` and `figma_file` entries when `default_team_id` is configured (filtered by `allowed_file_keys` when set).
