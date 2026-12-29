<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# kickside/slack

Slack bot-token and Socket Mode connector for KickSide agents, MCP clients, Workflows, KB10, and Dashboards.

## Quick start

1. Create a Slack app with Socket Mode enabled, install it to your workspace, and obtain:
   - **Bot User OAuth Token (`xoxb-...`)** with `channels:read`, `channels:history`, `chat:write`, `reactions:write`, `users:read` (plus `groups:*`/`im:*`/`mpim:*` for private channels and DMs).
   - **App-Level Token (`xapp-...`)** with `connections:write`.
2. Add a **Slack** connection in **Connections** (tokens are stored encrypted in `secret_fields`).
3. Attach the least-privilege agent trait via `kickside-connection-trait-picker`:
   - **Slack Reader** (`kickside.slack.traits:slack_reader`) — read-only channels, messages, and users
   - **Slack Operator** (`kickside.slack.traits:slack_operator`) — approval-gated message posting and reactions
   - **Slack Manager** (`kickside.slack.traits:slack_manager`) — combined read + approval-gated writes

## Capabilities & Composability

- **Connection & Live Socket Mode:** Implements `kickside.connection:connection`, `kickside.connection:reply_provider`, and normalized DM/channel ingress (`kickside.dm:receive`, `kickside.channel:receive`) over Socket Mode with no public webhook URL required.
- **MCP Presets (`meta.type: mcp.preset`):** `kickside.slack.traits:preset.reader` and `kickside.slack.traits:preset.operator` with explicit `meta.tool_ids`.
- **Typed Client Contract (`kickside.slack:client`):** Bound on `kickside.slack.connection:slack_connection` for Workflows and downstream modules.
- **Automation Source (`kickside.data:pullable`):** `kickside.slack.source:channel_messages` for syncing Slack channel history into KB10, Workflows, and Dashboards.
- **In-App Guide:** Published as `kickside.slack.docs:guide` (`connectors/slack/guide.md`).

## Privacy & Security

- Outbound HTTP functions and the Socket Mode worker enforce `deny_private_http` and `deny_plain_http`, and redact bot/app tokens on error and log paths.
- Every mutating tool action (`SlackWrite`: `send_message`, `add_reaction`) declares `meta.approval: { required: true, approve_all: true }` and enforces component `WRITE` access.
- Live replies require a sealed turn proof before accessing private bot tokens.

## License

[KickSide Community License 1.0](https://github.com/kicksideai/providers/blob/main/LICENSE.md)
