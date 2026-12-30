<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Intercom Support Sync, Writable Note Sink, and Webhooks

`kickside/intercom` provides three pullable data sources, one idempotent writable conversation-note sink, and two decoupled webhook contract methods for building automated support pipelines.

## 1. Pullable Automation Sources (`kickside.intercom.source`)

All three sources implement `kickside.data:pullable` with `context_required: [component_id]`, emit fixed-width UTC RFC3339NANO `source_version` stamps (`YYYY-MM-DDTHH:MM:SS.000000000Z`), and pass capacity-scoped `errors.RATE_LIMITED` through as typed RPC errors for engine pacing:

- **Intercom Conversations (`intercom_conversations`):** Queries `POST /conversations/search` sorted by `updated_at` ascending with `starting_after` pagination. Tracks a bounded deterministic `seen_at_wm` set (capped at 200 IDs) at the current `watermark_sec` so multiple conversations updated within the same Unix second are never dropped across pages or subsequent polls. If more than 200 conversations share the exact same watermark second, at-least-once re-emission occurs until the watermark advances, which is safe for idempotent upserts. Supports optional `state`, `team_assignee_id`, and `backfill_since` filters. Its `reconcile.pull_keys` listing covers every conversation regardless of these filters.
- **Intercom Contacts (`intercom_contacts`):** Queries `POST /contacts/search` sorted by `updated_at` ascending with `starting_after` pagination and the same bounded `seen_at_wm` same-second tie tracking (200-ID cap with safe at-least-once re-emission if exceeded within a single second). Supports optional `role` (`user` or `lead`) and `backfill_since` filters. Intercom matches timestamps by calendar day, so each poll re-reads the watermark day. Archived contacts cannot be listed, so this source has no reconcile listing.
- **Intercom Help Center Articles (`intercom_articles`):** Enumerates `GET /articles` across all pages in a `complete` coverage pass (`pass_key`, `scope_key`, `final`) with `reconcile.pull_keys` so reconciliation can detect removed articles. Supports optional `state` (`published` or `draft`) and `parent_id` collection filters; the reconcile listing covers every article.

## 2. Writable Conversation-Note Sink (`kickside.intercom.sink:intercom_conversation_note`)

The conversation-note sink implements `kickside.data:writable` (`delivery: at_most_once`, `input_shape: record`, `operations: { upsert: {} }`) for posting triage summaries or escalation alerts onto Intercom conversations:

- **Internal notes by default:** Unless explicitly configured otherwise, every write posts an internal admin note (`message_type = "note"`), invisible to end customers.
- **Explicit opt-in for public customer replies:** Sending a customer-visible reply requires setting both `config.message_type = "comment"` and `config.allow_public_reply = true`. Input records cannot escalate a note sink to a public reply.
- **Idempotent resync protection (`noop`):** When the automation engine supplies an existing `dest_ref`, the sink strictly validates the `dest_ref` schema (`conversation_id`, `part_id`, `region`, `message_type`) and verifies exact parity against the target `conversation_id`, authoritative connection `region`, and configured `message_type`. Valid matches return `result = "noop"` without making any outbound HTTP call so resyncs never post duplicate notes or replies. Any mismatch fails closed with `invalid_request`.
- **Failure classification:** Transient upstream or transport failures return `code = "provider_unavailable"`, `scope = "provider"`, `retriable = true`; capacity-scoped `errors.RATE_LIMITED` passes through directly as a typed RPC error.

## 3. Verifying and Normalizing Intercom Webhooks

Downstream webhook receivers should call `kickside.intercom:client` in two clean steps:

1. Call `verify_webhook_signature({ payload = raw_body, signature = headers["X-Hub-Signature"] })`. Intercom signs raw request bodies with `sha1=<40-hex>` HMAC-SHA1 using your app `client_secret`. Verification runs in an isolated function with zero outbound HTTP egress permissions and uses `crypto.constant_time_compare`.
2. After verifying `valid == true`, call `normalize_webhook_payload({ payload = raw_body })` to extract structured event metadata (`id`, `topic`, `app_id`, `created_at`, `item.type`, `item.id`, `item.state`, `item.conversation_id`, `item.contact_id`) in a pure function with zero secret or network access.
