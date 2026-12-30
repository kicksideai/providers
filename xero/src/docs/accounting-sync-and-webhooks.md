<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Xero Accounting Syncs, Contact Sink, and Webhook Verification

`kickside/xero` integrates with KickSide Automations and Data Sync through three incremental pullable sources, one tenant-scoped writable contact sink, and constant-time webhook signature verification.

## 1. Pullable Accounting Sources

Three `kickside.data:pullable` bindings and `kickside.automation.port` declarations are included:

- `kickside.xero.source:xero_invoices` (`invoices_source`, reconcile `pull_invoices_keys`) — streams sales invoices (`ACCREC`) and bills (`ACCPAY`), emitting `op: "delete"` when status becomes `DELETED`.
- `kickside.xero.source:xero_contacts` (`contacts_source`, reconcile `pull_contacts_keys`) — streams customer and supplier contact updates, including archived contacts. Every reconcile listing covers all records of its kind regardless of the source filters.
- `kickside.xero.source:xero_payments` (`payments_source`, reconcile `pull_payments_keys`) — streams invoice payments, emitting `op: "delete"` when status becomes `DELETED`.

### Incremental Watermark and Same-Second Tie Safety

- Each source sends Xero's `If-Modified-Since` HTTP header (1-second UTC RFC1123 GMT resolution) and paginates with 1-based `page` queries.
- Both Microsoft JSON Date values (`/Date(1700000000123+0000)/`) and ISO-8601 timestamps in `UpdatedDateUTC` are normalized to fixed-width UTC `RFC3339NANO` (`YYYY-MM-DDTHH:MM:SS.nnnnnnnnnZ`) for strictly bytewise-monotonic `source_version` comparisons.
- Across multi-page sweeps, the cursor locks `active_since_sec` and maintains a bounded deterministic `seen_at_wm` map (`{ [id] = source_version }`) at the watermark second so records sharing the same second are never dropped regardless of UUID order or page boundary.
- When `capacity_http` trips a provider rate-limit window, the capacity-scoped `errors.RATE_LIMITED` error is passed straight through as a typed RPC error so the automation round scheduler parks until `retry_at_ms`.

## 2. Writable Contact Sink (`xero_contact`)

`kickside.xero.sink:xero_contact` implements `kickside.data:writable` (`delivery: at_least_once`, `input_shape: record`, `operations: { upsert: {} }`):

- Validates the writing automation's `origin` via `kickside.data:writable_sink.origin(req)`.
- Enforces `ACCESS.WRITE`, `access_mode == "read_write"`, and tenant resolution; transient `errors.UNAVAILABLE` failures during connection or settings lookup map cleanly to `provider_unavailable` (`scope: "provider"`, `retriable: true`).
- When `dest_ref` is absent, creates a new Xero contact and returns `{ entity: "Contact", tenant_id, id }`.
- When `dest_ref` is present, strictly validates `dest_ref.entity == "Contact"`, `dest_ref.tenant_id == conn.tenant_id`, and UUID format on `dest_ref.id`. Any cross-tenant or malformed `dest_ref` fails closed as `invalid_request` (`scope: "item"`, `retriable: false`) without dispatching an HTTP write.

## 3. Webhook Signature Verification

Call `verify_webhook_signature({ payload, signature })` on the `kickside.xero:client` contract binding to validate incoming Xero `x-xero-signature` headers:

- Computes `base64(HMAC-SHA256(raw_payload, webhook_key))` and compares using `crypto.constant_time_compare`.
- Resolves `webhook_key` from the connection's encrypted `private_context.webhook_key` or admin workspace setting `kickside.xero.oauth:webhook_key`.
- Runs with secret-only policies and zero outbound HTTP egress policies.
