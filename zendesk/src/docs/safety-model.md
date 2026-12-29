<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Zendesk Internal Notes vs Public Replies Safety Model

Customer support mistakes are high-visibility because a single public comment immediately emails the requester. `kickside/zendesk` enforces layered defense-in-depth so AI agents cannot accidentally email customers.

## Layer 1 — Connection-Level Guardrails

- **Read-only by default (`access_mode: read_only`):** Every new Zendesk connection refuses all four write operations (`create_ticket`, `add_internal_note`, `update_ticket`, `post_public_reply`) server-side with `PERMISSION_DENIED` before making any outbound HTTP call.
- **Public replies disabled by default (`allow_public_replies: false`):** Even on a `read_write` connection, `post_public_reply` (and `create_ticket` with `public: true`) is rejected server-side unless an administrator explicitly opts in by checking **Allow public customer replies**.
- **Support group allowlist (`allowed_group_ids`):** When configured, every ticket read (`list_tickets`, `get_ticket`, `list_ticket_comments`, `get_ticket_metrics`, `search_tickets`, `pull_tickets`) and every write (`create_ticket`, `add_internal_note`, `update_ticket`, `post_public_reply`, `ticket_note_sink`) enforces membership in the allowed support groups.

## Layer 2 — Capability Separation

Assign the least-privileged agent capability and matching `tool_access` policy for each role:

- **`zendesk_reader`** (policy `reader_tools`): 10 read-only tools for inspecting tickets, comments, SLA metrics, users, organizations, groups, and Help Center articles. Cannot mutate tickets or email customers.
- **`zendesk_triage`** (policy `triage_tools`): All 10 read tools plus approval-gated `ZendeskAddInternalNote` and `ZendeskUpdateTicket`. Intentionally excludes public replies and ticket creation so it can never email external customers.
- **`zendesk_agent`** (policy `operator_tools`): Full superset with all 10 read tools plus approval-gated `ZendeskAddInternalNote`, `ZendeskUpdateTicket`, `ZendeskCreateTicket`, and double-gated `ZendeskPostPublicReply`.

## Layer 3 — Human Approval and `confirm: true` Double-Gating

- All four mutating tools declare `approval: { required: true, approve_all: true }` and require both `state.read` and `state.write` MCP scopes.
- `ZendeskPostPublicReply` additionally requires `confirm: true` in its tool arguments and enforces both `confirm == true` and `allow_public_replies == true` server-side.
- The automation sink `kickside.zendesk.sink:ticket_note` unconditionally writes `comment.public = false` and rejects any payload requesting `public: true`.

## Layer 4 — Transport and Secret Isolation

- Before request dispatch, `url_guard` pins requests strictly to `https://<subdomain>.zendesk.com/api/v2/...` on port 443 (rejecting octal IPv4, trailing-dot hosts, userinfo, backslashes, fragments, and path traversal), and every outbound HTTP function attaches Wippy `http_client` security policies (`deny_private_http`, `deny_plain_http`, and `deny_metadata_http` blocking AWS/GCP/Azure `169.254.*` and Alibaba CGNAT `100.100.100.200`).
- As post-response defense-in-depth, `api.lua` rejects `3xx` responses and fails closed if `reply.url` is missing, changes origin, or leaves `/api/v2/`.
- Raw API tokens, Base64-encoded Basic Auth credentials, and upstream `5xx` response bodies are redacted before returning errors.
