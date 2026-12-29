<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Shopify Refund and Order Cancellation Guardrails

Financial and stock mutations on a live Shopify store carry direct operational and monetary impact. `kickside/shopify` enforces **five independent layers of defense** before any mutation is sent to Shopify.

## Layer 1 — Connection-Level `read_only` Default

Every Shopify connection defaults to `access_mode = read_only`. Even if a user or agent has `shopify_operator`, `shopify_catalog`, or `shopify_fulfillment` attached, all six mutating operations (`update_product`, `adjust_inventory`, `create_fulfillment`, `add_order_note_tags`, `cancel_order`, `create_refund`) and the `product_catalog_sink` are rejected server-side with `PERMISSION_DENIED` unless the connection administrator explicitly enables `access_mode = read_write`.

## Layer 2 — Component ACL (`ACCESS.WRITE`) and Split Tool Policies

- Read tools (`reader_tools` policy) require `state.read` and open the connection with `component.ACCESS.READ`.
- Catalog, fulfillment, and operator policies (`catalog_tools`, `fulfillment_tools`, `operator_tools`) grant role-scoped write tools requiring `state.read` + `state.write` and open the connection with `component.ACCESS.WRITE`.
- `module_access` and `module_runtime` never shadow tool policies.
- Inaccessible or unknown connection IDs always return `NOT_FOUND` without disclosing whether the connection exists, while transient storage failures are preserved as retriable errors.

## Layer 3 — Mandatory Inbox Human Approval

Every mutating tool declares `meta.approval: { required: true, approve_all: true }`. Agents cannot execute refunds, cancellations, fulfillments, inventory adjustments, or catalog edits silently; every request pauses in KickSide Inbox for a human reviewer to inspect exact order IDs, amounts, reasons, and line items.

## Layer 4 — Explicit Confirmation and REST Pre-Flight Deduplication

- `ShopifyAdjustInventory` requires `confirm: true` to confirm signed stock deltas before modifying warehouse availability.
- `ShopifyCancelOrder` and `ShopifyCreateRefund` require both `confirm: true` and a unique `idempotency_key` (8–255 printable non-whitespace characters).
- **Important Shopify Admin REST limitation:** Shopify's Admin REST API (`2025-01`) does **not** enforce HTTP `Idempotency-Key` headers natively on `/refunds.json` or `/cancel.json`. Strict server-side idempotency is only provided by Shopify's GraphQL Admin API (`@idempotent`).
- To protect sequential retries on REST, `kickside/shopify` implements application-level pre-flight deduplication:
  - **`create_refund`:** Appends `[idempotency:<key>]` to the refund `note` and queries `GET /orders/{id}/refunds.json` before issuing `POST /refunds.json`. If an existing refund already carries `[idempotency:<key>]`, the existing refund is returned immediately with `deduplicated = true` and zero second `POST`.
  - **`cancel_order`:** Fetches `GET /orders/{id}.json` before issuing `POST /cancel.json`. If `order.cancelled_at` is already populated, the already-cancelled order is returned with `already_cancelled = true` and `deduplicated = true` and zero duplicate `POST`.
- **Concurrent race caveat:** Because REST pre-flight checks are read-then-write rather than atomic server locks, operators must avoid dispatching two concurrent in-flight refund calls with the same key simultaneously. For high-concurrency automated refund pipelines requiring strict atomic server-side idempotency, use Shopify's GraphQL Admin API `@idempotent` directive.

## Layer 5 — Server-Side `max_refund_amount` Ceiling and Currency Parity

Each connection defines `max_refund_amount` (default **500** in shop currency units). Before calling `POST /admin/api/{version}/orders/{id}/refunds.json` or `/cancel.json`:

1. The service fetches `GET /orders/{id}.json` and verifies that any requested `currency` (or transaction `currency`) matches `order.currency` exactly, refusing cross-currency mismatches so the `max_refund_amount` ceiling cannot be bypassed via currency conversion.
2. If an explicit `amount` or `transactions` array is provided, the service sums the total and rejects any request exceeding `max_refund_amount`.
3. If `refund_line_items` or `shipping` is provided without an explicit amount, the service calls Shopify's `/refunds/calculate.json` first and enforces `max_refund_amount` against the server-calculated total before executing the refund.
4. Requests above the ceiling are rejected immediately with `INVALID`, requiring a store administrator to either process the high-value refund in Shopify Admin directly or adjust the connection ceiling.

## 64-Bit Shopify Resource IDs

Shopify resource IDs (`order_id`, `product_id`, `location_id`, `inventory_item_id`, `fulfillment_order_id`, `parent_id`, `line_item_id`) are 64-bit integers that exceed IEEE-754 `float64` safe integer precision (`2^53 - 1`). Always pass Shopify IDs as decimal **strings** (for example `"820982911946154508"`); `kickside/shopify` serializes them directly as exact unquoted 64-bit JSON integer literals without `float64` conversion.

## Webhook Integrity (`verify_webhook_hmac`)

When receiving Shopify order or refund webhooks in KickSide workflows, verify every request using `kickside.shopify:client.verify_webhook_hmac`:

- Pass the exact raw HTTP request body as `payload` and the `X-Shopify-Hmac-Sha256` header as `hmac_header`.
- Verification computes Base64 HMAC-SHA256 using the encrypted `webhook_secret` inside the connection and compares digests in constant time — downstream flows never read the raw secret.
