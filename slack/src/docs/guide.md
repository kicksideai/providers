<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# Slack Connector Guide

Connect a Slack workspace bot to KickSide for live Socket Mode DM/channel conversations, role-tiered agent tools, MCP presets, typed workflow calls, and scheduled channel-message syncing.

## Authentication & Required Scopes

Slack uses two encrypted credentials stored in `secret_fields` (`[bot_token]`, `[app_token]`):

1. **Bot User OAuth Token (`xoxb-...`)** — grants Web API access:
   - Read channels & history: `channels:read`, `channels:history`, `groups:read`, `groups:history`, `im:read`, `im:history`, `mpim:read`, `mpim:history`
   - Read users: `users:read`
   - Post messages & reactions: `chat:write`, `reactions:write`
2. **App-Level Token (`xapp-...`)** — requires `connections:write` to open Socket Mode connections via `apps.connections.open` (no public webhook URL required).

## Role-Tiered Agent Traits & MCP Presets

Attach the least-privilege trait via `kickside-connection-trait-picker`:

- **Slack Reader** (`kickside.slack.traits:slack_reader`) — Read-only access (`list_channels`, `get_channel`, `get_messages`, `get_message`, `list_users`, `get_user`) via `SlackRead`.
- **Slack Operator** (`kickside.slack.traits:slack_operator`) — Approval-gated writes (`send_message`, `add_reaction`) via `SlackWrite`.
- **Slack Manager** (`kickside.slack.traits:slack_manager`) — Full read (`SlackRead`) plus approval-gated writes (`SlackWrite`).

External MCP credentials can mint directly against:

- `kickside.slack.traits:preset.reader` — `SlackRead` (`state.read`)
- `kickside.slack.traits:preset.operator` — `SlackRead` + `SlackWrite` (`state.read`, `state.write`)

## Approval Boundaries & Security

- **Approval gating:** `kickside.slack.traits:slack_write` (`SlackWrite`) declares `meta.approval: { required: true, approve_all: true }`. Every message post and emoji reaction pauses for explicit human approval in KickSide Inbox and requires `WRITE` access on the Slack connection component.
- **Reply proofs:** Live DM/channel replies through `kickside.connection:reply_provider` verify sealed turn proofs (`reply_authorization.reserve` / `complete`) before reading private bot credentials.
- **Egress protection:** Outbound HTTP functions and the Socket Mode worker attach `deny_private_http` and `deny_plain_http`; tokens are scrubbed by `credential_redaction` on all error paths and worker logs.
- **Exact-ID policies:** `module_access` and `module_runtime` enumerate exact entry IDs with zero wildcard grants.

## Larger-System Composability

### Typed Client Contract (`kickside.slack:client`)

Workflows and downstream modules open `kickside.slack:client` bound on `kickside.slack.connection:slack_connection` (`context_required: [component_id]`) to call `list_channels`, `get_channel`, `get_messages`, `get_message`, `list_users`, `get_user`, `post_message`, and `add_reaction` without handling tokens.

### Automation Source (`kickside.data:pullable`)

- **Slack Messages** (`kickside.slack.source:channel_messages`, binding `kickside.slack.source:messages_source`) — Pulls Slack channel messages incrementally with descending multi-page watermark promotion (`oldest` / `pending_oldest`), and supports reconcile via `kickside.slack.source:pull_keys`. Because Slack's `conversations.history` filters by message creation timestamp (`ts`) rather than edit time, `edited.ts` versioning in `dedup_key` distinguishes edits observed during initial backfill or active passes rather than re-fetching messages older than the committed `oldest` watermark.

## KickSide Recipes

- **KB10 Channel Knowledge Sync:** Wire `kickside.slack.source:channel_messages` into a Data Sync targeting KB10 so `#engineering` or `#incidents` announcements become searchable knowledge.
- **Inbox-Reviewed Comms Agent:** Give an agent `kickside.slack.traits:slack_manager` to summarize channel discussions with `SlackRead` and propose status updates via `SlackWrite` gated by human approval.
- **Workflow Alerts:** Open `kickside.slack:client` inside a Workflow to post incident alerts or release notifications to a designated channel.
- **Live Support Bot:** Bind the connection to `kickside.channel` / `kickside.dm` so the Socket Mode hub routes live workspace DMs and mentions into KickSide agent sessions.
