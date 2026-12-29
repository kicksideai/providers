<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/intercom

Connect Intercom workspaces (US, EU, and AU regions) to KickSide via the Intercom REST API v2.11. Inspect conversations, contacts, companies, Help Center articles, and admins; run approval-gated support actions; verify Intercom `X-Hub-Signature` webhooks; pull conversations, contacts, and articles into automations; and write idempotent internal notes or opt-in customer replies through a writable sink.

## Capabilities

- **Connection (`kickside.intercom.connection:connection`):** Admin-protected private context storing `access_token`, optional `client_secret`, regional endpoint (`us`, `eu`, `au`), `access_mode` (`read_only` default or `read_write`), optional `default_admin_id`, and strictly validated `timeout_seconds` (`5`–`120`).
- **Typed Client Contract (`kickside.intercom:client`):** 9 read methods, 5 write methods, secret-isolated `verify_webhook_signature` (HMAC-SHA1 via `hash.hmac_sha1` + `crypto.constant_time_compare`), and pure metadata-only `normalize_webhook_payload`.
- **Agent Traits & MCP Presets (`kickside.intercom.traits`):**
  - `intercom_reader` / `preset.reader`: 9 read-only tools (`state.read`).
  - `intercom_support` / `preset.support`: 9 read tools + 4 approval-gated conversation actions (`intercom_add_internal_note`, `intercom_reply_conversation`, `intercom_update_conversation_state`, `intercom_tag_conversation`).
  - `intercom_operator` / `preset.operator`: full read access + all 5 approval-gated write tools including `intercom_create_or_update_contact`.
- **Pullable Automation Sources (`kickside.intercom.source`):**
  - `intercom_conversations` (`POST /conversations/search` ascending by `updated_at` with `starting_after` cursor and same-second watermark tie tracking).
  - `intercom_contacts` (`POST /contacts/search` ascending by `updated_at` with `starting_after` cursor and same-second watermark tie tracking).
  - `intercom_articles` (`GET /articles` paginated complete pass with `reconcile.pull_keys`).
- **Writable Conversation-Note Sink (`kickside.intercom.sink:intercom_conversation_note`):** Posts internal notes by default (public customer replies only when explicitly opted in), with strict `dest_ref` schema + `conversation_id` and `region` parity so resyncs return `noop` and never post duplicates.
- **Embedded Documentation (`kickside.intercom.docs`):** Setup, safety model, and support sync/webhook guides under `connectors/intercom/`.

## Verification

```bash
make -C intercom lockrefresh
make -C intercom lint
make -C intercom test
make -C intercom test-pg
```
