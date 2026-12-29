<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Calendly Scheduling Sync, Single-Use Link Sink, and Webhook Verification

`kickside/calendly` provides three `kickside.data:pullable` sources with key reconciliation, one `at_most_once` writable sink for single-use scheduling links, and secret-isolated webhook helpers.

## Pullable Data Sources

All three Calendly pullable sources use non-lossy complete-pass enumeration (`coverage.mode = complete` with deterministic `pass_key`, `scope_key`, and `final`) paired with monotonic fixed-width UTC RFC3339NANO `source_version` values. Because Calendly's `GET /scheduled_events` endpoint does not filter by `updated_at` and meetings or invitees are regularly booked, rescheduled, canceled, or marked no-show out of `start_time`/`created_at` order, complete-pass scanning guarantees zero silent data loss while engine deduplication skips unchanged versions.

### 1. Calendly Scheduled Events (`calendly_scheduled_events`)

- Streams scheduled meetings from `GET /scheduled_events` ordered by `start_time:asc` with `page_token` pagination in a complete pass (`coverage.mode = complete`).
- Scans the configured `min_start_time` / `max_start_time` window, defaulting to a bounded 90-day lookback through 365-day lookahead window locked across all pages of each pass when omitted.
- Emits fixed-width UTC RFC3339NANO `updated_at` + `status` versions so out-of-order bookings, reschedules, and cancellations for earlier `start_time` values are always captured.
- Implements `reconcile.pull_keys` (`pull_scheduled_events_keys`) over the exact same window for reconciliation parity.

### 2. Calendly Event Types (`calendly_event_types`)

- Streams event types from `GET /event_types` as a paginated complete pass (`coverage.mode = complete`) with a stable `pass_key` and `scope_key`.
- Emits fixed-width UTC RFC3339NANO + active/inactive state versions and implements `reconcile.pull_keys` (`pull_event_types_keys`).

### 3. Calendly Invitees (`calendly_invitees`)

- Paginates across scheduled events in the configured or default bounded window (`coverage.mode = complete`) and fetches `GET /scheduled_events/{uuid}/invitees` ordered by `created_at:asc`.
- Automatically skips calling `GET /scheduled_events/{uuid}/invitees` for events where `invitees_counter.total == 0`.
- Tracks UUID-anchored mid-pass resume cursors (`window_min_start_time`, `window_max_start_time`, `event_page_token`, `after_event_uuid`, `resume_event_uuid`, `after_event_start_time`, `invitee_page_token`) and emits `updated_at|status|no_show` versions so cancellations and no-show updates on older invitees are never dropped after newer invitees are created.
- Implements `reconcile.pull_keys` (`pull_invitees_keys`).

## Writable Scheduling Link Sink (`calendly_scheduling_link`)

- **Delivery guarantee:** `delivery: at_most_once`, `input_shape: record`, declaring `operations: { upsert: {} }` only.
- **Lead qualification & guardrails:** Enforces `writable_sink.origin(req)`, `ACCESS.WRITE`, `access_mode = read_write`, strict `event_type` URI validation, and caller-side pre-flight `allowed_invitee_domains` checks (note: Calendly single-use booking URLs are bearer links not email-bound by Calendly itself).
- **Idempotent `dest_ref` parity `noop`:** When a re-delivery already carries a valid `dest_ref` (`{ booking_url, owner, owner_type: "EventType" }`) matching the requested `event_type`, the sink returns `result = "noop"` without minting a second link.
- **Ambiguous 2xx handling:** If Calendly returns HTTP 2xx with a missing or invalid `booking_url`, `service.create_scheduling_link` returns `error_kind = "invalid_response"` (`retryable = false` for direct callers), and the sink maps it to `code = "provider_unavailable"` with `retriable = true` so the `at_most_once` engine routes the delivery to `UNCERTAIN` with zero automatic retry. Deterministic 4xx errors map to item-scoped `invalid_request`.

## Webhook Verification and Payload Normalization

- **`verify_webhook_signature`:** Parses `Calendly-Webhook-Signature` (`t=<unix>,v1=<hex>`), enforces server-clock replay-window tolerance (default 300 seconds, max 600 seconds), computes `HMAC-SHA256(t .. "." .. raw_payload, signing_key)`, and compares digests using `crypto.constant_time_compare`. Requires a bound `component_id` context and executes with zero outbound HTTP policies.
- **`normalize_webhook_payload`:** Pure metadata-only helper with zero policies and zero service imports. Normalizes `invitee.created`, `invitee.canceled`, `invitee_no_show.created`, `invitee_no_show.deleted`, and `routing_form_submission.created` (emitting `submission_uri`/`submission_uuid`/`routing_form_uri` rather than misattributing routing form submissions as invitees) while redacting tokens, secrets, and JWTs.
