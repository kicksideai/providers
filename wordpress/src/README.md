<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# KickSide WordPress

Bind `kickside.wordpress.connection:wordpress_connection` to a canonical public HTTPS WordPress site or multisite subsite. Enter a username and application password. For WooCommerce stores running on the same WordPress site, optionally add scoped WooCommerce REST API v3 credentials (`wc_consumer_key` and `wc_consumer_secret`), a `wc_webhook_secret` for webhook verification, and set `wc_access_mode` to `read_write` when WooCommerce writes are needed. All credentials are stored as Component secrets (`read_access: admin`). The member-scope requirement defaults to platform Members. Assign the individual tool grants for Reader, Editor, Publisher, Moderator, Administrator, WooCommerce Reader, and WooCommerce Manager as needed. WordPress and WooCommerce authorize each REST operation for the connected credentials.

The provider rejects URL userinfo so a pasted credential cannot be saved in the site address. It checks URL-encoded text as well as raw text to keep pasted credentials out of query strings and returned links, which can be logged or shared.

## Tools and workflow

Reader browses WordPress content and the site catalog. Editor creates or updates nonpublic content, manages terms and uploads or edits media. Publisher can publish, schedule, edit public records and move posts to or from Trash. Moderator can reply, approve, unapprove, mark spam or use the stock non-forced comment Trash route. Administrator manages navigation, settings, users, plugins and permanent deletion. Users, settings, plugin inventories and site health have dedicated Administrator read tools.

WooCommerce Reader reads products, product variations, orders, order notes, customers, coupons, and sales reports via `/wp-json/wc/v3/`, and verifies WooCommerce `X-WC-Webhook-Signature` headers using secret-isolated constant-time HMAC-SHA256 verification with zero outbound HTTP egress. WooCommerce Manager provides approval-gated tools (`confirm: true`, requiring `wc_access_mode: read_write`) to create or update products, update order statuses, create order notes, and create coupons. WooCommerce grants are completely separate from standard WordPress grants so existing WordPress installations never receive unintended commerce permissions.

A direct tool write is a single attempt and has no replay ledger. Repeating a create call can create another record. Direct WooCommerce mutations return non-retryable errors if a 2xx response body cannot be confirmed. To review a proposal, place the writer on the approved edge of a Workflow Inbox Decision block. The rejected edge should end or branch elsewhere.

Term assignment has its own tool and sink. To version-check a custom taxonomy assignment, read the record with `content_read`, `edit_context: true` and the selected `taxonomy`, then pass the returned version to `term_assign`. Use the Administrator navigation tool for classic menus, menu items and block navigation.

Stock REST mutations are non-atomic. The version hash catches changes observed before the write, but concurrent changes can still land between the read and the mutation. This includes edits and term assignments limited to nonpublic content. Workflows that require atomic compare-and-write cannot use these stock REST operations. Stock WordPress REST also lacks theme activation and plugin version-upgrade operations.

## Automation

Posts, pages, custom post types, terms, media, approved comments, WooCommerce products (`wc_products`), WooCommerce orders (`wc_orders`), and WooCommerce customers (`wc_customers`) are available as pullable sources with reconciliation key listing. WordPress content sources return provenance and external versions, and attachment resolution verifies the bound site, record version, and public visibility before materializing content. WooCommerce product and order sources use `modified_after` with `dates_are_gmt=true` and bounded same-second tie cursors; WooCommerce customers paginate deterministically by ascending ID.

Five at-most-once sinks create immutable drafts, upsert nonpublic content, upload media, assign terms, or upsert WooCommerce products (`wc_product`). Automation owns admission, uncertain delivery and committed destinations. Content upsert uses the supplied destination and version after checking its origin, site and connection. Draft and media sinks keep a supplied destination and return `noop`. Term assignment uses the input version for a new destination and the committed version for subsequent updates to that record and taxonomy. The WooCommerce product sink enforces `wc_access_mode: read_write` pre-send (`permission_denied`, non-retriable) and maps unconfirmable post-2xx responses to retriable `provider_unavailable` for `UNCERTAIN` tracking. The provider returns destination references and failure metadata through the writable contract.
