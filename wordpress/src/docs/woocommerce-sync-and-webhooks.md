<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# WooCommerce Sync Sources, Product Sink, and Webhook Verification

## Pullable Sync Sources

Three `kickside.data:pullable` automation sources operate on the existing WordPress connection over `/wp-json/wc/v3/`:

- **WooCommerce Products (`kickside.wordpress.source:wc_products`):** Incrementally pulls `/wp-json/wc/v3/products` using `orderby=modified`, `order=asc`, `dates_are_gmt=true`, and `modified_after` shifted backward by a 60-second overlap window to account for WooCommerce's exclusive `WP_Date_Query` comparison. When `status` is unset or `any`, runs the active pass followed by an explicit `status=trash` pass so trashed products emit `op = "delete"` (since WooCommerce `status=any` excludes trash). Setting `status` directly to `trash` is rejected on sync sources; use `any` to receive delete events. Tracks a bounded deterministic `seen` map at the watermark timestamp so same-second modifications across pages are never skipped or re-emitted indefinitely, preserves `backfill_since` lower bounds without watermark regression, and supports 2-pass SHA-256 verified full-key reconciliation via `wc_products_keys`.
- **WooCommerce Orders (`kickside.wordpress.source:wc_orders`):** Incrementally pulls `/wp-json/wc/v3/orders` with `orderby=modified`, `order=asc`, `dates_are_gmt=true`, `modified_after` with a 60-second backward overlap, active-then-trash passes when `status` is unset or `any`, and bounded same-second tie tracking. Supports optional non-trash `status` and `backfill_since` filters plus 2-pass SHA-256 verified full-key reconciliation via `wc_orders_keys`.
- **WooCommerce Customers (`kickside.wordpress.source:wc_customers`):** Paginates `/wp-json/wc/v3/customers` deterministically with `orderby=id` and `order=asc` (because WooCommerce REST API v3 does not natively filter customers by `modified_after`). Computes a deterministic `source_version` from modification timestamp and canonical field hash so profile, billing, and shipping updates are detected reliably. Supports optional `role` and `backfill_since` filters plus 2-pass SHA-256 verified full-key reconciliation via `wc_customers_keys`.

## Writable Product Sink

The `kickside.wordpress.sink:wc_product` automation port (`wc_product_sink`, `operations: { upsert: {} }`, `delivery: at_most_once`) creates (`POST /products`) or updates (`PUT /products/:id`) WooCommerce products:

- Enforces writing origin (`origin` matching `automation_ref.id`) and validates `dest_ref` (`entity = "wc_product"`, matching `site`, `component_id`, `origin`, and positive integer `id`).
- Pre-send `read_only` refusal returns `permission_denied` (`retriable = false`, `scope = "connection"`) so automation records a clean failure rather than an uncertain delivery.
- Post-2xx non-JSON, malformed, or unconfirmable responses return `provider_unavailable` (`retriable = true`, `scope = "provider"`) so at-most-once automation preserves `UNCERTAIN` delivery state instead of duplicating products.
- Direct agent tool writes (`wc_create_product`, `wc_update_product`, `wc_update_order_status`, `wc_create_order_note`, `wc_create_coupon`) treat post-2xx unconfirmable responses as **non-retryable** so direct callers inspect store state before retrying.

## Secret-Isolated Webhook Verification

WooCommerce signs webhook deliveries with `X-WC-Webhook-Signature`, computed as Base64-encoded HMAC-SHA256 over the exact raw HTTP request body using the webhook secret.

- `kickside.wordpress.woocommerce:verify_wc_webhook_signature` and the agent tool `kickside.wordpress.traits:wc_verify_webhook` load `wc_webhook_secret` exclusively from encrypted component private context and compare signatures with `crypto.constant_time_compare`.
- Neither entry imports `http_client` or attaches outbound HTTP egress policies, ensuring zero network egress during webhook verification.
- `kickside.wordpress.woocommerce:normalize_wc_webhook_payload` is a pure function with zero secret or network access that normalizes `X-WC-Webhook-*` headers, handles WooCommerce `webhook_id=...` ping payloads, and extracts normalized entity metadata from JSON webhook bodies.
