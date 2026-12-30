<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/shopify

Shopify Admin REST API (`2026-10`) commerce connector for KickSide. Connects one or more Shopify stores with a Custom App Admin API access token to read store metadata, products, inventory levels, orders, customers, and per-currency sales summaries — plus approval-gated catalog, inventory, fulfillment, order cancellation, and refund operations, constant-time webhook HMAC verification, pullable automation sources, and a PIM-to-Shopify writable catalog sink.

## Quick start

1. In Shopify Admin (**Settings → Apps and sales channels → Develop apps**), create a Custom App and configure Admin API scopes (start with read scopes only if you only need reporting and dashboards).
2. In KickSide **Connections → Shopify**, configure:
   - **Shop domain** (`shop_domain`): Canonical `*.myshopify.com` subdomain (strictly validated against `^[a-z0-9][a-z0-9-]*\.myshopify\.com$`).
   - **Admin API access token** (`access_token`): Stored encrypted in private component context; never returned to callers or logged.
   - **Access mode** (`access_mode`): `read_only` (default, recommended) or `read_write` (required for approval-gated mutations and the PIM catalog sink).
   - **Max refund amount guardrail** (`max_refund_amount`): Single-refund ceiling in shop currency units (default `500`), enforced server-side before calling Shopify.
   - **Advanced** (collapsed by default):
     - `api_version`: Shopify Admin REST API version in `YYYY-MM` format (default `2026-10`).
     - `webhook_secret`: Optional Shopify webhook signing secret used by `verify_webhook_hmac` (stored encrypted in `secret_fields`).
     - `timeout_seconds`: HTTP request timeout in seconds (`5`–`120`, default `20`).

## Agent traits and MCP presets

- **Shopify Reader (`shopify_reader`, `preset.reader`):** `ShopifyGetShop`, `ShopifyListProducts`, `ShopifyGetProduct`, `ShopifyListInventoryLevels`, `ShopifyListOrders`, `ShopifyGetOrder`, `ShopifyListCustomers`, `ShopifyGetCustomer`, `ShopifyGetSalesSummary` (`state.read`, read-only).
- **Shopify Catalog (`shopify_catalog`):** Shop/product/inventory reads plus approval-gated `ShopifyUpdateProduct` and `ShopifyAdjustInventory` (`confirm: true`).
- **Shopify Fulfillment (`shopify_fulfillment`):** Shop/order/customer reads plus approval-gated `ShopifyCreateFulfillment` and `ShopifyAddOrderNoteTags`.
- **Shopify Operator (`shopify_operator`, `preset.operator`):** All 9 read tools plus all 6 approval-gated write tools including `ShopifyCancelOrder` and `ShopifyCreateRefund` (`confirm: true` + `idempotency_key` + `max_refund_amount` ceiling).

## Automation sources and PIM catalog sink

- **Pullable sources (`kickside.data:pullable` + `kickside.automation.port`):** `products` and `inventory_levels` declare `reconcile.pull_keys`, which lists every item regardless of the source filters. `orders` and `sales_summary` declare none: Shopify returns only the last 60 days of orders without `read_all_orders`, so no complete listing exists.
  - `kickside.shopify.source:orders` — Feeds Dashboards, CRM, and fulfillment Workflows.
  - `kickside.shopify.source:products` — Feeds KickSide PIM and catalog Dashboards.
  - `kickside.shopify.source:inventory_levels` — Feeds replenishment Workflows and low-stock alerts.
  - `kickside.shopify.source:sales_summary` — Feeds executive Dashboards with strictly per-currency totals.
- **Writable sink (`kickside.data:writable` + `kickside.automation.port`):**
  - `kickside.shopify.sink:product_catalog` — Syncs PIM product catalog records into Shopify (upsert creates/updates products; delete archives safely; strictly requires `read_write` access mode).

## Consuming `kickside.shopify:client`

Downstream modules open the typed contract without ever handling `access_token` or `webhook_secret`:

```lua
local component = require("component")

local client, err = component.open(connection_id, component.ACCESS.READ, "kickside.shopify:client")
local summary, s_err = client:get_sales_summary({ created_at_min = "2025-01-01T00:00:00Z" })
local check, v_err = client:verify_webhook_hmac({ payload = raw_body, hmac_header = hmac_hdr })
```

## Security guarantees

- **Strict `https:443` `*.myshopify.com/admin/api/*` guard:** `url_guard` validates `shop_domain` strictly against `^[a-z0-9][a-z0-9-]*\.myshopify\.com$`, rejects non-HTTPS, non-443 ports, trailing dots, octal IPv4, metadata hosts (including `100.100.100.200`), userinfo, backslashes, fragments, and path traversal, and every outbound HTTP function attaches `provider_http_egress_policy`, `deny_private_http`, `deny_plain_http`, and `deny_metadata_http`.
- **Fail-closed 2xx JSON & token/5xx redaction:** Empty/malformed/wrong-shape 2xx responses fail closed (`invalid_response`, `retryable = true`) so broken proxy responses can never wipe reconcile receipts; `X-Shopify-Access-Token`, `shpat_*`/`shpss_*` tokens, exact secrets, and raw 5xx bodies are strictly redacted.
- **Financial & mutation guardrails:** Connections default to `read_only`; mutating calls require `ACCESS.WRITE` + `access_mode == "read_write"`; `adjust_inventory`, `cancel_order`, and `create_refund` require `confirm: true`; `cancel_order` and `create_refund` require `idempotency_key`, verify currency parity against `order.currency`, enforce `max_refund_amount` server-side, and perform REST pre-flight deduplication (`[idempotency:<key>]` note check on `GET /orders/{id}/refunds.json` and `cancelled_at` check on `GET /orders/{id}.json`, since Shopify Admin REST ignores HTTP `Idempotency-Key` headers; concurrent in-flight races still require operator care, and strict atomic server-side idempotency requires GraphQL `@idempotent`). All 64-bit Shopify IDs must be passed as decimal strings and are serialized as exact 64-bit JSON integer literals without `float64` precision loss.
- **Exact-ID least privilege:** `module_access`, `module_runtime`, `reader_tools`, `catalog_tools`, `fulfillment_tools`, and `operator_tools` enumerate every entry ID explicitly with zero `*` wildcards and zero policy shadowing.

## Development

```sh
make -C shopify lockrefresh
make -C shopify lint test
make -C shopify test-pg
```
