<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Shopify PIM, CRM, Inbox, and Dashboard Recipes

`kickside/shopify` ships four `kickside.data:pullable` automation sources, one `kickside.data:writable` automation sink, and four role-scoped agent traits so commerce data flows cleanly across KickSide.

## 1. Executive Commerce Dashboard (`sales_summary` and `orders`)

- **Sources:** `kickside.shopify.source:sales_summary` and `kickside.shopify.source:orders`.
- **How it works:** `sales_summary` emits one item per ISO currency (`USD`, `EUR`, `GBP`, etc.) containing `gross_sales`, `discounts_total`, `tax_total`, `refunded_total`, `net_sales`, `order_count`, `paid_order_count`, `cancelled_order_count`, `average_order_value`, and `units_sold`. Currencies are strictly partitioned and never summed together.
- **Dashboard widgets:** Bind KPI tiles to `net_sales` and `average_order_value` filtered by `currency`, and a trend chart to `orders` grouped by `created_at`.

## 2. KickSide PIM to Shopify Catalog Sync (`products` and `product_catalog`)

- **Inbound discovery:** Pull existing SKUs and variant IDs from `kickside.shopify.source:products` into KickSide PIM.
- **Outbound sync:** Bind your PIM export flow to `kickside.shopify.sink:product_catalog` on a `read_write` Shopify connection.
  - `upsert` without `dest_ref.object_id` creates a new Shopify product and returns `{ result: "created", dest_ref: { object_type: "product", object_id }, dest_version }`.
  - Subsequent `upsert` calls include `dest_ref.object_id` to update titles, HTML descriptions, pricing variants, status, and tags cleanly.
  - `delete` sets the Shopify product `status` to `"archived"` rather than performing a destructive hard delete.
- **Interactive curation:** Attach the `shopify_catalog` trait to merchandising agents for approval-gated copy edits (`ShopifyUpdateProduct`) and confirmed stock adjustments (`ShopifyAdjustInventory`).

## 3. Low-Stock Replenishment Workflow (`inventory_levels`)

- **Source:** `kickside.shopify.source:inventory_levels` (keyed deterministically by `<location_id>:<inventory_item_id>` with monotonic RFC3339 `source_version` when `updated_at` is present).
- **Flow:** Schedule a periodic pull, filter rows where `available <= reorder_threshold`, join product and SKU details from `products`, and post replenishment alerts to Slack or create purchase-order tasks in Inbox.

## 4. Customer Support and Order Triage in Inbox (`shopify_fulfillment` / `shopify_operator` and CRM)

- **CRM enrichment:** Sync `kickside.shopify.source:orders` into KickSide CRM to surface lifetime order history alongside HubSpot or Salesforce contacts.
- **Support copilot:** Attach `shopify_fulfillment` to Tier-1 support agents so they can inspect orders (`ShopifyGetOrder`), tag VIP or escalated tickets (`ShopifyAddOrderNoteTags`), and submit carrier tracking (`ShopifyCreateFulfillment`) — every write pauses in Inbox for supervisor sign-off.
- **Refund desk:** Reserve `shopify_operator` for Tier-2 billing agents with `max_refund_amount` set to your automatic approval threshold; high-value refunds fail closed before hitting Shopify.
