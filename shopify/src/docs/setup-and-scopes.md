<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Shopify Custom App Setup and Scopes

`kickside/shopify` connects to your store's Shopify Admin REST API (`2026-10`) using a **Shopify Custom App** Admin API access token (`shpat_...`) and an optional webhook signing secret (`shpss_...`).

## 1. Create a Custom App in Shopify Admin

1. Sign in to your store's Shopify Admin (`https://admin.shopify.com/store/<handle>`).
2. Navigate to **Settings → Apps and sales channels → Develop apps**.
3. Click **Create an app** (for example, `KickSide Commerce Connector`).
4. Open **Configuration → Admin API integration** and select only the least-privilege scopes required by your KickSide traits and automation flows.

## 2. Recommended Admin API Scopes by Capability

- **Shopify Reader (`shopify_reader`) and Pullable Automation Sources (`orders`, `products`, `inventory_levels`, `sales_summary`):**
  - Recommended `access_mode`: `read_only`
  - Shopify scopes: `read_products`, `read_inventory`, `read_locations`, `read_orders`, `read_customers`
- **Shopify Catalog (`shopify_catalog`) and PIM Catalog Sink (`product_catalog`):**
  - Recommended `access_mode`: `read_write`
  - Shopify scopes: all Reader scopes plus `write_products`, `write_inventory`
- **Shopify Fulfillment (`shopify_fulfillment`):**
  - Recommended `access_mode`: `read_write`
  - Shopify scopes: all Reader scopes plus `read_assigned_fulfillment_orders`, `write_assigned_fulfillment_orders`, `read_merchant_managed_fulfillment_orders`, `write_merchant_managed_fulfillment_orders`, `write_orders`
- **Shopify Operator (`shopify_operator` — cancellations and refunds):**
  - Recommended `access_mode`: `read_write`
  - Shopify scopes: all scopes above plus order cancellation and refund permissions under `write_orders`

> **Historical orders note:** By default Shopify's `read_orders` scope returns orders from the last 60 days. Request `read_all_orders` in Shopify Partner or Custom App settings if your Dashboards or sales summaries need older history.

## 3. Configure the Connection in KickSide

1. Click **Install app** in Shopify Admin and reveal the **Admin API access token** (`shpat_...`) once.
2. In KickSide **Connections → Shopify**, enter:
   - **Shop domain:** Your canonical `<store>.myshopify.com` domain (strictly lowercase `^[a-z0-9][a-z0-9-]*\.myshopify\.com$`). Custom storefront domains like `shop.example.com` are rejected to enforce the `*.myshopify.com` HTTPS:443 SSRF boundary.
   - **Admin API access token:** Paste `shpat_...`. Stored encrypted in `secret_fields`; never returned in API responses or logs.
   - **Access mode:** Keep `read_only` unless enabling approval-gated writes or the PIM catalog sink.
   - **Max refund amount guardrail:** Maximum single-refund amount in shop currency units (default `500`).
   - **Webhook signing secret (Advanced):** Copy the webhook signing secret (`shpss_...`) from **Settings → Notifications → Webhooks** if downstream KickSide flows verify inbound webhooks via `kickside.shopify:client.verify_webhook_hmac`.
3. Click **Test connection** to verify `GET /admin/api/2026-10/shop.json` and run **Discover resources** to list store locations and collections.
