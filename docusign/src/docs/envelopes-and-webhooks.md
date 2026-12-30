<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# DocuSign Envelopes, Automation Sources, Sink, and Connect Webhooks

## 1. Pullable Automation Sources

`kickside/docusign` ships two `kickside.data:pullable` sources with `reconcile.pull_keys` support:

- **`kickside.docusign.source:docusign_envelopes`** — Polls `GET /envelopes` incrementally using `from_date` and `start_position` pagination. Tracks a bounded, deterministic `seen_at_wm` map (capped at 200 sorted envelope IDs per watermark second, which is safe for idempotent upserts if more than 200 envelopes change within the exact same second) at the `lastModifiedDateTime` second so envelopes modified in the same second across pages or polls are preserved without duplicate churn. Emits fixed-width UTC RFC3339NANO `source_version` strings (`YYYY-MM-DDTHH:MM:SS.NNNNNNNNNZ`) for strict bytewise monotonic ordering. The reconcile listing covers every envelope of the account: it ignores `status`, `folder_ids` and `backfill_since` and pages by creation time.
- **`kickside.docusign.source:docusign_templates`** — Enumerates the DocuSign template catalog across paginated complete passes (`coverage.mode = "complete"`) with fixed-width UTC RFC3339NANO `source_version` derived from `lastModified`.

Both sources pass capacity-scoped `errors.RATE_LIMITED` through as typed RPC errors so the automation engine applies shared connection backpressure.

## 2. Idempotent Writable Envelope Sink

`kickside.docusign.sink:docusign_envelope` implements `kickside.data:writable` (`delivery: at_most_once`, `input_shape: record`, `operations: { upsert: {} }`):

- Validates `writable_sink.origin(req)` and requires non-empty `identity_key` and `idempotency_key`.
- Defaults to creating safe drafts (`status: "created"`) unless `input.status` or `config.default_status` is explicitly `"sent"`.
- **Strict `dest_ref` idempotency:** When `dest_ref` is already present for an item, the sink validates `{ envelope_id, account_id }`, authenticates the connection, verifies `dest_ref.account_id == conn.account_id`, and returns `status: "noop"` without sending a duplicate signature request. Cross-account or malformed `dest_ref` payloads fail closed with item-scoped `invalid_request`.
- **Non-blocking domain rejections:** When a single record contains a recipient email outside `allowed_recipient_domains`, the sink returns item-scoped `invalid_request` (`scope: "item"`, `retriable: false`) so that one rejected item does not park the entire automation in `BLOCKED_ACCESS`.
- **Transient resilience:** Transient `UNAVAILABLE` or `TIMEOUT` errors during connection validation return `provider_unavailable` (`scope: "provider"`, `retriable: true`).

## 3. DocuSign Connect HMAC-SHA256 Webhooks

Use the `kickside.docusign:client` contract methods to process incoming DocuSign Connect JSON v2.1 webhooks:

1. Call `verify_webhook_signature({ payload = raw_body, headers = req_headers })` (or pass `signature = header_value`). The verifier computes HMAC-SHA256 over the raw payload, base64-encodes the digest, and compares against all `X-DocuSign-Signature-1..N` headers using `crypto.constant_time_compare` to support zero-downtime key rotation.
2. Call `normalize_webhook_payload({ payload = raw_body })` to extract a clean, metadata-only event summary (`event`, `account_id`, `envelope_id`, `status`, `email_subject`, timestamps, and signer statuses) without decrypting any secrets.
