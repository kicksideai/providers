<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/zendesk

Connect **Zendesk Support** and **Zendesk Help Center** to KickSide so AI agents, MCP clients, and automations can inspect tickets, triage queues with private internal notes, sync Help Center articles directly into KB10, and draft customer replies under human approval.

## What this module provides

- **Secure Zendesk connection (`kickside.zendesk.connection:connection`):** Authenticates via Zendesk `{email}/token` API token with strict subdomain validation (`^[a-z0-9][a-z0-9-]*$`), encrypted token storage, `read_only` default mode, optional `allowed_group_ids` write scoping, and `allow_public_replies: false` by default.
- **Typed client contract (`kickside.zendesk:client`):**
  - Read: `get_me`, `list_tickets`, `get_ticket`, `list_ticket_comments`, `search_tickets`, `list_users`, `list_organizations`, `list_groups`, `list_help_center_articles`, `get_ticket_metrics`.
  - Write (gated by `ACCESS.WRITE`, `access_mode: read_write`, `allowed_group_ids`, and `allow_public_replies` for public replies): `create_ticket`, `add_internal_note`, `post_public_reply`, `update_ticket`.
- **Three safety-tiered agent capabilities & two MCP presets:**
  - `zendesk_reader` / `preset.reader` — 10 read-only inspection tools.
  - `zendesk_triage` — read tools plus approval-gated `ZendeskAddInternalNote` and `ZendeskUpdateTicket` (cannot email customers).
  - `zendesk_agent` / `preset.operator` — full read plus approval-gated `ZendeskCreateTicket` and double-gated `ZendeskPostPublicReply` (`confirm: true` + `allow_public_replies: true`).
- **Automation sources & sink:**
  - `kickside.zendesk.source:tickets` (`kickside.data:pullable`) — feeds Work, CRM, Dashboards, and SLA alerts.
  - `kickside.zendesk.source:help_center_articles` (`kickside.data:pullable`, `class: [kickside.docs]`) — syncs Help Center articles as clean Markdown directly into **KB10**.
  - `kickside.zendesk.sink:ticket_note` (`kickside.data:writable`) — appends private internal triage notes only (never public replies).
- **Attached guides (`kickside.zendesk.docs`):** Setup, internal-note vs public-reply safety model, and Help Center → KB10 + Inbox Review workflow recipes.
