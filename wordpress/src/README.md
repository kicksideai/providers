<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# WordPress module

Bind `kickside.wordpress.connection:wordpress_connection` to a stock WordPress site or multisite subsite. The connection needs a canonical public HTTPS root, username and application password. The password is a Component secret. The provider probes `/wp/v2/users/me` and places discovery capabilities in each resource’s metadata.

Production requires a released Wippy with `http_client.request_no_redirect`. Wippy 0.3.74a lacks the primitive, and the connector refuses credentialed requests under it. Function policies restrict HTTP egress. The host supplies the receipt database through `target_db`. The member-scope requirement defaults to the platform Members group. The module declares its Uploads and Inbox dependencies.

| Trait | Write capabilities |
| --- | --- |
| Reader | Reads that WordPress permits. Use edit context for raw content and versioned writes. Settings, health, users, plugins and menu locations have the additional WordPress checks listed in the [provider README](../README.md). |
| Editor | Draft, pending and private creation and nonpublic updates. Restore revision content, update and assign terms, and upload or edit media. Requires the appropriate post type and taxonomy grants or `upload_files`. |
| Publisher | Public creation and edits, status transitions, scheduling, Trash/restore and revision restoration. Requires the type’s relevant edit, publish or delete grants for the target. |
| Moderator | Reply and moderate comments with `moderate_comments`. |
| Administrator | User and settings updates, classic menus and navigation, plugin installation and activation state, and permanent deletion. Requires the corresponding WordPress user, option, theme, plugin or object capability. |

Review can be enabled on a connection or in the bound write context. The approved Inbox form carries a `wordpress` object with `actor`, `connection_id`, `operation` and `payload`. For draft and publish tools, the payload contains `origin` (the `tool:` prefix plus the actor ID), `identity_key` (the proposal ID), `idempotency_key` and `input` (the proposed content). The writer also needs `review_id` identifying the stored decision. Generic mutations authorize their origin, target, delivery key and normalized mutation input. Rejected, missing and mismatched decisions cannot send a mutation.

The source ports expose posts, pages, custom types, terms, media and approved comments. The writable ports create drafts, upsert nonpublic content, upload media and assign terms. An upsert with a destination reference uses that identity’s stored receipt and requires the last destination version. Tools and sinks use the same domain writers. The final pre-write re-read narrows the race window. WordPress can still accept a concurrent write between the final read and the mutation.
