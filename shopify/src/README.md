<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/shopify

Connect one or more Shopify stores to KickSide via the **Shopify Admin REST API (`2026-10`)** for catalog, inventory, order, customer, and per-currency sales analytics — with approval-gated commerce mutations, constant-time webhook HMAC verification, pullable automation sources, and a writable PIM catalog sink.

## Setup

1. Create a Custom App in Shopify Admin (**Settings → Apps and sales channels → Develop apps**) and enable the Admin API scopes matching your workload (`read_products`, `read_inventory`, `read_locations`, `read_orders`, `read_customers`; add write scopes only when enabling `read_write` mode).
2. Add a **Shopify** connection in KickSide using your `*.myshopify.com` subdomain and Admin API access token (`shpat_...`).
3. Leave **Access mode** set to `read_only` for reporting/dashboards, or switch to `read_write` and set **Max refund amount guardrail** (default `500`) when enabling approval-gated writes or PIM catalog sync. Pass 64-bit Shopify resource IDs as decimal strings. Note that Shopify Admin REST ignores HTTP `Idempotency-Key` headers, so `cancel_order` and `create_refund` perform application-level pre-flight deduplication (checking `cancelled_at` and `[idempotency:<key>]` refund notes before issuing `POST`; concurrent in-flight races require operator care, and strict server-side idempotency requires Shopify GraphQL `@idempotent`).

## Capabilities, contracts, and automation ports

- **Connection (`kickside.shopify.connection:connection`):** Implements `kickside.contract:component`, `kickside.connection:connection`, `kickside.contract:deletable`, and the typed `kickside.shopify:client` contract (16 methods including `verify_webhook_hmac`).
- **Agent traits & MCP presets (`kickside.shopify.traits`):** `shopify_reader`, `shopify_catalog`, `shopify_fulfillment`, `shopify_operator`, plus `preset.reader` and `preset.operator`. All 6 mutating tools require Inbox approval (`approval.required: true`).
- **Pullable sources (`kickside.shopify.source`):** `orders`, `products`, `inventory_levels`, and `sales_summary` (`kickside.data:pullable` + `kickside.automation.port`).
- **Writable sink (`kickside.shopify.sink`):** `product_catalog` (`kickside.data:writable` + `kickside.automation.port`) for PIM-to-Shopify catalog synchronization.
- **Guides (`kickside.shopify.docs`):** Attached `wippy.documentation.page` guides covering Custom App scopes, refund safety guardrails, and PIM/CRM/Inbox/Dashboard recipes.
