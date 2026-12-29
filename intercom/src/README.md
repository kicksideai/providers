<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/intercom

Connect your Intercom workspace (US, EU, or AU regional API) to KickSide to inspect customer conversations, contacts, companies, Help Center articles, and admins, execute approval-gated support workflows, verify Intercom webhooks, and run incremental data syncs and idempotent conversation-note sinks.

## What this module provides

- **Connection (`kickside.intercom.connection:connection`):** Stores `access_token` and optional `client_secret` in encrypted admin-protected component private context (`read_access: admin`). Supports US (`api.intercom.io`), EU (`api.eu.intercom.io`), and AU (`api.au.intercom.io`) workspaces, `read_only` (default) vs `read_write` access modes, optional `default_admin_id`, and strict `timeout_seconds` validation (`5`–`120`).
- **Typed client contract (`kickside.intercom:client`):** Exposes 9 read methods (`get_workspace`, `list_conversations`, `get_conversation`, `search_conversations`, `list_contacts`, `get_contact`, `list_companies`, `list_articles`, `list_admins`), 5 write methods (`add_internal_note`, `reply_conversation`, `update_conversation_state`, `tag_conversation`, `create_or_update_contact`), secret-isolated `verify_webhook_signature`, and pure metadata-only `normalize_webhook_payload`.
- **Agent capabilities & MCP presets (`kickside.intercom.traits`):**
  - `intercom_reader` and `preset.reader`: 9 read-only inspection tools (`state.read`).
  - `intercom_support` and `preset.support`: 9 read tools + 4 approval-gated conversation tools (internal notes, replies, state/assignment updates, tagging).
  - `intercom_operator` and `preset.operator`: full read access + all 5 approval-gated write tools including contact creation and updates.
- **Pullable Automation Sources (`kickside.intercom.source`):** Incremental `intercom_conversations` and `intercom_contacts` sources (ascending `updated_at` search with `starting_after` pagination and same-second tie handling) plus complete-pass `intercom_articles` with `reconcile.pull_keys`.
- **Writable Conversation-Note Sink (`kickside.intercom.sink:intercom_conversation_note`):** Internal notes by default, explicit opt-in for public customer replies, and strict `dest_ref` parity `noop` preventing duplicate notes or replies on resync.
- **Built-in documentation (`kickside.intercom.docs`):** Publishes guides under `connectors/intercom/` covering setup, the security and trust boundary model, and support sync and webhook integration.

## Security guarantees

- **Admin-only private configuration:** `region`, `access_mode`, `default_admin_id`, `timeout_seconds`, `access_token`, and `client_secret` are read exclusively from admin-protected `private_context`, never from user-writable `public_meta`.
- **Hardened regional egress:** Outbound HTTP is pinned by both `url_guard` and `provider_http_egress_policy` strictly to `https://api(.eu|.au)?.intercom.io(:443)?/`, alongside `deny_private_http`, `deny_plain_http`, and `deny_metadata_http`, with 3xx refusal, response URL origin+path parity checks, 10 MiB body cap, 5xx body suppression, and Bearer/JWT/secret redaction.
- **Secret and egress isolation:** `lifecycle.lua` (`get_status`, `delete`) and `webhook_normalize.lua` (`normalize_webhook_payload`) carry zero secret or HTTP policies; `verify_webhook_signature` carries secret policies only with zero outbound HTTP policies.
- **Approval & confirmation gates:** All 5 write tools require `approval: { required: true, approve_all: true }`, `[state.read, state.write]`, component `ACCESS.WRITE`, `access_mode == "read_write"`, and explicit `confirm == true`.
