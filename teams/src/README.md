<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/teams module reference

## Registry namespaces

- `kickside.teams` — `ns.definition`, host dependencies (`kickside/component`, `kickside/connection`, `kickside/contract`), and `public_router` requirement.
- `kickside.teams.client` — Bot Framework HTTPS allowlist (`url_guard`), Entra ID client-credentials OAuth cache (`auth`), Bot Framework v3 REST client (`api`), and connection-scoped executor (`service`).
- `kickside.teams.connection` — `contract.binding` implementing `kickside.contract:component`, `kickside.connection:connection`, `kickside.contract:deletable`, and `kickside.connection:reply_provider`.
- `kickside.teams.webhook` — Public Activity webhook endpoint (`POST /teams/webhook`), bearer/JWT/tenant/secret verification, `@mention` stripping, DM/channel normalization, and bounded activity deduplication.
- `kickside.teams.security` — Exact-ID `module_access` & `module_runtime` policies (zero `*` wildcards), `secret_context_dispatch`, `secret_context_read`, `deny_private_http`, and `deny_plain_http`.
- `kickside.teams.traits` — Public tools (`TeamsListConversations`, `TeamsRead`, `TeamsSendMessage`), public traits (`teams_reader`, `teams_operator`), and MCP presets (`preset.reader`, `preset.operator`).

## Contracts

- `kickside.connection:connection`: `get_status`, `test_connection`, `discover_resources`
- `kickside.connection:reply_provider`: `send_reply`, `update_reply`, `send_status`
- `kickside.contract:component`: `get_status`
- `kickside.contract:deletable`: `delete`
