<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# WordPress and WooCommerce Setup and Authentication

WooCommerce runs inside WordPress under `/wp-json/wc/v3/` and shares the single `kickside.wordpress.connection:wordpress_connection` connection binding. You do not configure a second site connection for WooCommerce.

## Connection Fields

- **Site URL (`site_url`, required):** Canonical public HTTPS WordPress site or multisite subsite root. Trailing `/wp-json`, `/wp-json/wp/v2`, or `/wp-json/wc/v3` suffixes are stripped automatically. Plain HTTP, URL userinfo, and private/loopback targets are blocked.
- **WordPress username (`username`, required):** WordPress user account paired with the application password.
- **Application password (`application_password`, required, secret):** Generated in WordPress under **Users > Profile > Application Passwords** and stored encrypted in private component context (`read_access: admin`).
- **WooCommerce consumer key (`wc_consumer_key`, optional, secret):** Scoped WooCommerce REST API v3 consumer key (`ck_...`) generated under **WooCommerce > Settings > Advanced > REST API**.
- **WooCommerce consumer secret (`wc_consumer_secret`, optional, secret):** Scoped WooCommerce REST API v3 consumer secret (`cs_...`). Both `wc_consumer_key` and `wc_consumer_secret` must be configured together when used.
- **WooCommerce access mode (`wc_access_mode`, optional, default `read_only`):** Set to `read_only` for store inspection, reporting, and syncs, or `read_write` to enable approval-gated WooCommerce write tools and the WooCommerce product sink. Standard WordPress content tools are unaffected by `wc_access_mode`.
- **WooCommerce webhook secret (`wc_webhook_secret`, optional, secret):** Shared secret configured on a WooCommerce webhook for constant-time HMAC-SHA256 verification of `X-WC-Webhook-Signature`.

## Authentication Precedence

- All standard WordPress `/wp-json/wp/v2/*` calls always authenticate using the WordPress `username` and `application_password` over HTTPS Basic auth.
- WooCommerce `/wp-json/wc/v3/*` calls use `wc_consumer_key` and `wc_consumer_secret` over HTTPS Basic auth when both are configured.
- When `wc_consumer_key` and `wc_consumer_secret` are omitted, WooCommerce `/wp-json/wc/v3/*` calls seamlessly fall back to the shared WordPress `username` and `application_password` (the WordPress user must hold WooCommerce capabilities such as `manage_woocommerce`, `edit_products`, or `read_shop_order`).
- Every configured secret (`application_password`, `wc_consumer_key`, `wc_consumer_secret`, and their Base64 Basic auth encodings) is automatically redacted from errors and rejected from outbound URLs, query parameters, and projected responses.

## Capability Grants

WooCommerce tools use two dedicated, opt-in security grants that are completely separate from the five WordPress grants (`Reader`, `Editor`, `Publisher`, `Moderator`, `Administrator`):

- **WooCommerce Reader (`kickside.wordpress.security:commerce_reader_tools`):** Grants `wc_list_products`, `wc_get_product`, `wc_list_product_variations`, `wc_list_orders`, `wc_get_order`, `wc_list_order_notes`, `wc_list_customers`, `wc_list_coupons`, `wc_get_sales_report`, and the zero-egress `wc_verify_webhook` tool.
- **WooCommerce Manager (`kickside.wordpress.security:commerce_manager_tools`):** Grants approval-gated `wc_create_product`, `wc_update_product`, `wc_update_order_status`, `wc_create_order_note`, `wc_create_coupon`, and the `wc_product` writable sink. Every write tool requires `confirm: true` and `wc_access_mode: read_write`.

Existing WordPress grants never receive WooCommerce permissions automatically, and non-WooCommerce WordPress sites continue operating unchanged.
