<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Twilio Messaging, Verify v2, Pullable Sources, and SMS Sinks

This guide covers the agent capabilities, MCP presets, pullable automation sources, and writable SMS sink provided by `kickside/twilio`.

## Agent capabilities and MCP presets

Choose the least-privileged trait or MCP preset for each agent or client:

- **Twilio Reader (`twilio_reader` / `preset.reader`):** Grants read-only tools `twilio_get_account`, `twilio_list_messages`, `twilio_get_message`, `twilio_list_calls`, `twilio_get_call`, `twilio_list_phone_numbers`, and `twilio_list_verify_services` (`state.read`).
- **Twilio Messenger (`twilio_messenger` / `preset.messenger`):** Adds approval-gated `twilio_send_sms`, `twilio_start_verification`, and `twilio_check_verification` (`state.read`, `state.write`).
- **Twilio Operator (`twilio_operator` / `preset.operator`):** Full superset adding approval-gated `twilio_cancel_call` to cancel queued/ringing calls or complete in-progress calls (`state.read`, `state.write`).

## Pullable automation sources (`kickside.data:pullable`)

Two incremental automation source ports stream Twilio activity into KickSide syncs, Dashboards, or downstream sinks:

- **Twilio Messages (`kickside.twilio.source:twilio_messages`):** Polls `/2010-04-01/Accounts/{AccountSid}/Messages.json` in Twilio's native `DateSent`-descending order (without server-side `DateSent>` filtering, which would exclude `date_sent = null` queued messages) using watermark timestamp `wm_ts = max(date_sent, date_created)` and stopping pagination early only when the trailing page row has a non-null `date_sent` (and `wm_ts`) strictly below the watermark / inclusive `backfill_since` boundary. Combines a deterministically capped `seen_at_wm` set (`MAX_SEEN_AT_WM = 200` SIDs at the current watermark second) with bounded pending non-terminal record tracking (`MAX_PENDING = 50` newest-first `accepted`, `queued`, `sending`, `sent`, `scheduled`, or `receiving` messages, short-circuiting cleanly on 401/403/429/5xx/`invalid_response` outages) so queued messages and delayed post-midnight UTC status transitions are emitted reliably.
- **Twilio Calls (`kickside.twilio.source:twilio_calls`):** Polls `/2010-04-01/Accounts/{AccountSid}/Calls.json` in Twilio's native `StartTime`-descending order (without server-side `StartTime>` filtering so `start_time = null` queued/ringing calls are captured) using `wm_ts = max(start_time, date_created)` with safe trailing-row boundary termination, deterministic `seen_at_wm` deduplication (`MAX_SEEN_AT_WM = 200`), and pending non-terminal call tracking (`MAX_PENDING = 50` for `queued`, `ringing`, `in-progress`).

Both sources emit immutable `date_created` `occurred_at` values (fallback `date_sent`/`start_time` only if absent) distinct from `wm_ts = max(date_sent|start_time, date_created)` and mutation-driven fixed-width UTC RFC3339NANO (`2006-01-02T15:04:05.000000000Z`) `source_version` values, strictly pin every `next_page_uri` to `/2010-04-01/Accounts/<AccountSid>/<Resource>.json`, and pass capacity-scoped `errors.RATE_LIMITED` errors through intact so the automation engine respects connection retry floors. The `seen_at_wm` cursor map is deterministically sorted by SID and capped at `MAX_SEEN_AT_WM = 200` entries per watermark second (in extreme bursts exceeding 200 records in the same UTC second, SIDs sorted beyond entry 200 may be re-emitted on the following poll and are safely deduplicated downstream via `dedup_key`), and `cursor.pending` is bounded at `MAX_PENDING = 50` newest-first non-terminal SIDs (older non-terminal SIDs beyond 50 are evicted cleanly while newer Page 1 records are preserved across multi-page pulls).

## Writable SMS sink (`kickside.data:writable`)

- **Twilio SMS Sink (`kickside.twilio.sink:twilio_sms`):** Implements `kickside.data:writable` with `delivery: at_most_once`, `input_shape: record`, and writable operation `upsert` (returning `result: "created"` per the `kickside.data:writable` contract).
- **Origin and safety checks:** Enforces `writable_sink.origin(req)`, requires `idempotency_key`, validates connection credentials, origins, and sender configuration prior to item validation (so broken connection config or a missing sender returns `invalid_config` with `scope: connection` rather than poisoning items), and enforces `read_write` mode and `allowed_recipient_prefixes`.
- **Input and destination receipt:** Accepts `{ to, body, from?, messaging_service_sid?, status_callback? }` and returns `{ success: true, result: "created", dest_ref: { account_sid, message_sid, to, from }, dest_version }`.
