<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# WordPress & WooCommerce provider

Connect a self-hosted WordPress site or multisite subsite (with optional WooCommerce REST API v3 support) using a single consolidated connection. Use the canonical public HTTPS URL. KickSide stores credentials as encrypted Component secrets (`read_access: admin`).

WordPress 5.6 or later must have Application Passwords enabled for the site and the account. On the target site, open **Users > your WordPress user > Application Passwords** and create an application password. Paste it into the **Application password** field in the KickSide connection form. The account login password does not work.

For WooCommerce stores running on the site, you can either reuse the WordPress Application Password (when the account has WooCommerce capabilities such as `manage_woocommerce` or Shop Manager) or supply optional scoped **WooCommerce consumer key** (`ck_...`) and **WooCommerce consumer secret** (`cs_...`) generated under **WooCommerce > Settings > Advanced > REST API**. Set **WooCommerce access mode** to `read_write` (default `read_only`) to permit approval-gated WooCommerce mutations and the WooCommerce product sink, and optionally set **WooCommerce webhook secret** for constant-time `X-WC-Webhook-Signature` verification.

Your server must pass the `Authorization` header through to PHP. For Apache with FastCGI, keep this standard WordPress rule in the site's `.htaccess` after `RewriteEngine On` and before the routing rules.

```apache
RewriteRule .* - [E=HTTP_AUTHORIZATION:%{HTTP:Authorization}]
```

Function-scoped policies deny private and loopback destinations and plain HTTP, and the HTTP client strips Basic Authorization on redirects to unrelated HTTPS hosts. The client follows same-site HTTPS redirects and can retain Authorization across ports and subdomains.

Module access covers every tool; a connection must be shared with the person.

| Tool group | Operations |
| --- | --- |
| Reader | Read content, terms, media, comments and the site catalog. |
| Editor | Create and edit draft, pending or private content and assign terms to that content. Create and edit terms and media. Uploaded media is publicly reachable at its URL as soon as it is uploaded. Editing an in-use term changes public archives. |
| Publisher | Publish or schedule content, edit public content, and move content into or out of Trash. |
| Moderator | Reply to and moderate comments. Trashing uses the stock non-forced route and fails if Trash is disabled. |
| Administrator | Read and manage users, settings and plugins, read site health, manage navigation and permanently delete records. |
| WooCommerce Reader | Read products, product variations, orders, order notes, customers, coupons, and sales reports via `/wp-json/wc/v3/`, and verify `X-WC-Webhook-Signature` with zero outbound HTTP egress. |
| WooCommerce Manager | Approval-gated (`confirm: true`, `wc_access_mode: read_write`) product creation/updates, order status updates, order notes, coupon creation, and the WooCommerce product writable sink. |

WordPress and WooCommerce check the connected credentials’ permissions on each REST call. Use a dedicated Subscriber for public reads, Contributor for post drafts, or scoped WooCommerce REST API keys for store automation. The provider discovers active WordPress collections and optional `wc/v3` WooCommerce store collections during connection discovery without impacting non-WooCommerce WordPress sites.

Direct tool writes make one mutation attempt per call, with no replay ledger. Another call may create another record. To require review, connect the Inbox Decision block’s approved outcome to a WordPress or WooCommerce writer in the workflow. Sync and Automation reserve deliveries and supply the destination reference and version for later updates. For the exact port, sync, webhook, and version behavior, see the [module README](src/README.md).
