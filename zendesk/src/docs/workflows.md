<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Zendesk Help Center to KB10 and Inbox Review Workflow Recipes

`kickside/zendesk` ships pullable automation sources and a private-note writable sink designed to compose cleanly with **KB10**, **Work**, **Dashboards**, and **Inbox Review**.

## Recipe 1 — Sync Zendesk Help Center Articles straight into KB10

Because `kickside.zendesk.source:help_center_articles_source` declares `class: [kickside.docs]` and converts Zendesk Help Center HTML into clean Markdown (stripping scripts/styles), it plugs directly into a KB10 Knowledge Base sync flow:

1. Create a `read_only` Zendesk connection.
2. Add an automation dataflow with source **`kickside.zendesk.source:help_center_articles`**:
   - Select your Zendesk connection (`connection_id`).
   - Optionally filter by `locale` (for example `en-us`) and keep `include_drafts: false`.
   - Optionally set `backfill_since` for incremental onboarding.
3. Connect the output to your **KB10** docs sink. Each article arrives with:
   - `item_key`: `zendesk:article:<id>`
   - `payload.title`, `payload.content` (`text/markdown`), `payload.source_url`, `payload.label_names`, `payload.updated_at`.
4. Attach the synced KB10 knowledge base to your Support Triage and Support Agent assistants so every drafted answer cites verified Help Center documentation.

## Recipe 2 — Automated Ticket Triage with Private Internal Notes

Keep customer replies strictly human-reviewed while automating initial diagnosis:

1. Configure a Zendesk connection with `access_mode: read_write`, `allow_public_replies: false`, and `allowed_group_ids` scoped to your Tier-1 triage group.
2. Trigger a flow from **`kickside.zendesk.source:tickets`** (filtered by `status: new` and optional `group_id`). Reconciliation lists tickets through the incremental export, which includes archived tickets, followed by `/api/v2/tickets.json` for the most recent changes; source filters do not narrow this listing.
3. Have a triage agent equipped with `zendesk_reader` + your synced KB10 Help Center knowledge base classify the ticket, check SLA metrics (`ZendeskGetTicketMetrics`), and draft a suggested response.
4. Write the analysis and suggested draft back to the ticket via **`kickside.zendesk.sink:ticket_note`** (`kickside.data:writable`). Because this sink hardcodes `public: false`, the note is only visible to support agents.

## Recipe 3 — Human-in-the-Loop Customer Replies via Inbox Review

When you want an agent to send approved replies directly from KickSide:

1. Enable `allow_public_replies: true` on a dedicated `read_write` Zendesk connection scoped by `allowed_group_ids`.
2. Equip the support agent with **`zendesk_agent`**.
3. The agent inspects the ticket (`ZendeskGetTicket`, `ZendeskListTicketComments`), checks KB10 Help Center articles, optionally records internal reasoning with `ZendeskAddInternalNote`, and proposes a customer reply via `ZendeskPostPublicReply` with `confirm: true`.
4. KickSide pauses execution in **Inbox Review** so a human support lead inspects the exact outbound reply text and clicks **Approve** before Zendesk emails the customer.
