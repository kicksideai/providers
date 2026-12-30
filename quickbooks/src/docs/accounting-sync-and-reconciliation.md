<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# QuickBooks Online Accounting Sync, Reconciliation, and Customer Sink

The `kickside/quickbooks` connector ships four pullable accounting sources implementing `kickside.data:pullable` with key reconciliation (`reconcile.pull_keys`) and one writable customer sink implementing `kickside.data:writable`.

## Pullable Accounting Sources

All four sources bind `context_required: [component_id]`, emit payload-only records matching their declared `output_schema`, accept an optional RFC3339 `backfill_since` lower bound, and use composite `(MetaData.LastUpdatedTime, Id, SyncToken)` incremental ordering:

- **QuickBooks Invoices (`kickside.quickbooks.source:qbo_invoices`):** Streams invoices including `doc_number`, `customer_id`, `txn_date`, `due_date`, `total_amt`, `balance`, `currency`, `email_status`, and line items.
- **QuickBooks Customers (`kickside.quickbooks.source:qbo_customers`):** Streams customers including `display_name`, `company_name`, `email`, `phone`, `active`, and `balance`.
- **QuickBooks Payments (`kickside.quickbooks.source:qbo_payments`):** Streams customer payments including `customer_id`, `txn_date`, `total_amt`, `unapplied_amt`, `payment_ref_num`, and linked lines.
- **QuickBooks Bills (`kickside.quickbooks.source:qbo_bills`):** Streams vendor bills including `doc_number`, `vendor_id`, `txn_date`, `due_date`, `total_amt`, `balance`, and line items.

### Monotonic Versions, Second-Precision Filters, and Capacity Backoff

- QuickBooks Online Accounting API v3 filters `WHERE MetaData.LastUpdatedTime >= '...'` at second precision (`YYYY-MM-DDTHH:MM:SSZ`). Each source formats `WHERE` timestamps at second precision while composing `source_version` as `<fixed_width_utc_rfc3339nano>|<zero_padded_sync_token>` (for example, `2026-12-29T17:00:00.000000000Z|0000000000000001`).
- Including the zero-padded `SyncToken` guarantees that two updates to the same entity within the same 1-second tick produce distinct, strictly bytewise-monotonic `source_version` and `dedup_key` values and are never dropped.
- A multi-page incremental scan starts each page at the latest timestamp read, so a record updated during the scan cannot shift unread records past `STARTPOSITION`, which advances only while records of one second fill a page. The scan ends when `#rows < limit`, tracking a bounded `seen_at_wm` map (`id -> SyncToken`, capped at `MAX_SEEN_MAP = 5000` entries per identical 1-second timestamp; if an extreme burst exceeds 5,000 distinct records within the exact same second, downstream automation `dedup_key` still deduplicates overlap) rather than numeric `Id` inequalities so out-of-order same-second `Id` ties are never dropped across pages. Mid-scan cursors (`start_position > 1`) require `query_watermark` whenever `watermark_ts` is set and fail closed with `invalid_config` if missing.
- Capacity-scoped `errors.RATE_LIMITED` failures from `capacity_http` are passed through directly as typed RPC errors so `failure_classification` preserves `scope: "capacity"`, `retry_at_ms`, and `error.code` without shadowing.

### Key Reconciliation (`reconcile.pull_keys`)

Each source pairs with a reconcile key enumerator (`pull_invoices_keys`, `pull_customers_keys`, `pull_payments_keys`, `pull_bills_keys`) using valid QBO v3 `SELECT * FROM <Entity> ORDERBY Id ASC` (avoiding dotted `SELECT` projections that trigger Fault `4000`). Emitted `item_key` and `dedup_key` values match incremental pulls identically. Reconcile listings ignore `backfill_since`. The customer delta and listing include inactive customers (`Active IN (true, false)`).

## Writable Customer Sink (`kickside.quickbooks.sink:qbo_customer`)

- Declares `delivery: at_least_once`, `input_shape: record`, and `operations: { upsert: {} }`.
- Enforces `writable_sink.origin(req)`, required `idempotency_key`, `ACCESS.WRITE`, and `access_mode == "read_write"`.
- Performs idempotent lookup by `dest_ref.id` or exact `DisplayName` with `Active IN (true, false)` so deactivated customers are found cleanly instead of colliding with QBO Fault `6240`.
- Fails closed if an existing customer lacks a valid `id` or `SyncToken` (never falling through to `create_customer`), supports `active: false` on both create and update, and returns `{ realm_id, entity: "Customer", id }` in `dest_ref` alongside a `SyncToken`-aware UTC RFC3339NANO `dest_version`.
