<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# Zoom Meetings, 30-Day Cloud Recording Sync, Meeting Sink, and Webhooks

## Pullable Sources (`kickside.data:pullable`)

### `zoom_meetings`

Paginates `GET /v2/users/{userId}/meetings` in a complete pass (`coverage.mode = "complete"` with stable `pass_key`, `scope_key`, and `final = true` on the final page). Zoom lists only unexpired meetings, so this source has no reconcile listing. Recurring meeting occurrences that reuse the same numeric meeting `id` are disambiguated in `item_key` using their unique `uuid` (`zoom:<user_id>:meeting:<id>:<uuid>`). Each emitted item carries a fixed-width UTC RFC3339NANO timestamp paired with a deterministic content fingerprint in `source_version` so schedule or topic edits emit updated versions cleanly.

### `zoom_recordings` (Automatic 30-Day Multi-Window Chunking & 72-Hour Trailing Lookback)

Zoom restricts `GET /v2/users/{userId}/recordings` to a maximum of 30 inclusive calendar days (`[from, from + 29 days]`). `zoom_recordings` automatically chunks arbitrary backfill spans (`backfill_since` to today UTC) into consecutive 30-day windows, draining every `next_page_token` page within each window before advancing to the next chunk.

Because Zoom cloud transcripts often finish processing hours after a meeting's `start_time` (even after later meetings have already completed), incremental polls re-scan a bounded **72-hour (3-day) trailing lookback window** before `watermark_ts` while keeping a bounded `seen_at_wm` map of `recording_key -> source_version` pruned to `[watermark_ts - 72h, watermark_ts]`. Unchanged recordings within the lookback window are deduplicated and skipped, while any meeting whose `recording_files` or completed transcript (`file_type = "TRANSCRIPT"` or `"CC"`, `recording_type = "audio_transcript"`) changes produces a new version fingerprint and re-emits automatically. Recordings can only be listed in month-long date ranges, so this source has no reconcile listing.

### `zoom_users`

Paginates `GET /v2/users` in a complete pass with `reconcile.pull_keys` (`pull_users_keys`, covering active, inactive and pending users) and fixed-width UTC RFC3339NANO plus metadata fingerprint versioning.

## Writable Sink (`kickside.data:writable`)

`zoom_meeting` (`delivery: at_most_once`, `input_shape: record`, `operations: { upsert: {} }`) syncs scheduled meetings into Zoom:

- Validates `writable_sink.origin(req)`, `idempotency_key`, `ACCESS.WRITE`, `read_write` `access_mode`, and `allowed_host_domains`.
- When `dest_ref` (`{ meeting_id, user_id }`) is supplied, verifies `dest_ref.user_id` parity, fetches `GET /v2/meetings/{meeting_id}`, returns `result = "noop"` if desired fields already match, or updates via `PATCH /v2/meetings/{meeting_id}` returning `result = "updated"`.
- When `dest_ref` is absent, creates the meeting via `POST /v2/users/{user_id}/meetings`. If a 2xx POST omits `meeting_id`, the sink returns `provider_unavailable` (`retriable = true`, `scope = "provider"`) so the `at_most_once` engine routes the delivery to `UNCERTAIN` without risking duplicate meetings.
- Deterministic 4xx responses and `allowed_host_domains` rejections return item-scoped `invalid_request` (`retriable = false`, `scope = "item"`).

## Secret-Isolated Webhook Verification & Normalization

```lua
-- 1. Verify x-zm-signature and replay window (zero HTTP egress, secret-isolated)
local check, verr = client:verify_webhook_signature({
    raw_body = raw_body,
    signature = headers["x-zm-signature"],
    timestamp = headers["x-zm-request-timestamp"],
    max_age_seconds = 300,
})

-- 2. Normalize metadata safely (pure function, zero policies)
local event, nerr = client:normalize_webhook_payload({ raw_body = raw_body })

-- 3. Respond to Zoom endpoint.url_validation challenges (secret-isolated)
if event and event.is_url_validation then
    local challenge = client:create_url_validation_response({
        plain_token = event.plain_token,
    })
end
```
