<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# KickSide WordPress

Connect stock WordPress or a multisite subsite with its canonical public HTTPS site URL, a username, and an application password. Create the password in **Users → Profile → Application Passwords**. KickSide stores it in the encrypted Component secrets document. Revoke the password in WordPress to disable the connection.

Production requires a Wippy release that exports `http_client.request_no_redirect` and enforces network policy for that request. The latest verified release, **0.3.74a**, lacks that primitive. The provider fails closed before constructing the Authorization header. Requests use the earlier of the execution deadline and ten seconds, a 4 MiB response limit, and function policies that deny private addresses and plaintext HTTP. Treat a redirect as a request to correct the canonical site URL.

## Agent and MCP access

Grant each agent or credential the specific WordPress policy and bind a connection. Reads require Component READ. All mutations require Component WRITE and the corresponding trait or writable binding grant. Discovery reports the role, capabilities and available traits under resource metadata. The connected WordPress account must also hold the capabilities in this table.

| Trait | Surface | WordPress requirements |
| --- | --- | --- |
| Reader | List, search and get posts, pages and exposed custom types, revisions, terms, media, comments, users, site catalogs, menus, navigation, plugins, themes, settings and health. Read rendered content and request edit context for raw content and write versions. | Relevant REST read access. Edit-context reads and revisions require target edit access. Comment moderation reads require `moderate_comments`. Settings require `manage_options`, health requires `view_site_health_checks` or `manage_options`, plugin listing requires `activate_plugins`, and menu locations require `edit_theme_options`. A privileged user list requires `list_users`. |
| Editor | Create drafts, pending or private content. Update nonpublic records, copy a revision onto nonpublic content, create or update terms, replace term assignments on nonpublic content, upload media and update media metadata. | Type-specific create/edit capabilities, including edit-others permission for foreign content or author changes. Private status needs the type’s publish capability. Terms use the taxonomy’s `edit_terms` or `assign_terms`. Media needs `upload_files`, target edit access, and access to the KickSide upload or public HTTPS source. |
| Publisher | Create or update public content, schedule with an explicit UTC date, change status, move content to Trash, restore content, and copy a revision onto public content. | Type-specific edit, publish, and trash capabilities, including ownership and published/private variants. A stock Author can publish their own posts. |
| Moderator | Reply, approve, unapprove, spam and trash comments. | `moderate_comments` plus target comment or post access. |
| Administrator | Create, update and delete users with reassignment, update settings, manage menus and navigation where REST exposes their routes, install or toggle plugins, and permanently delete content, terms, media and comments. | The corresponding REST and object capabilities, including `create_users`, `edit_users`, `promote_users`, `delete_users`, `manage_options`, `edit_theme_options`, `install_plugins`, `activate_plugins`, and the target’s delete capability. |

A write can require Inbox review through the connection or bound tool context. Supply the Inbox decision ID. The provider checks the stored approval against the acting account, connection, operation, delivery key and payload. For suggest-only flows, give the agent Reader and put the writer on the approved branch of the Inbox Review Block. Details of the approval payload and host integration are in [the module reference](src/README.md).

## Automations and concurrency

Data Sync can pull posts, pages, public custom content, approved comments, media and taxonomy terms. Enable reconciliation on compatible destinations to remove records that disappear or become unpublished. WordPress destinations create reviewed drafts, upsert nonpublic content, upload media and assign terms. Stable source identity prevents a fresh delivery key from duplicating a confirmed creation. Reuse the same identity and delivery key when retrying an uncertain effect. The receipt records the actor and confirmed target, and stores status transitions when available.

Before changing an existing resource, fetch its edit-context version and pass that version to the writer. The provider re-reads the relevant fields immediately before sending the mutation. Stock WordPress ignores conditional write headers, so another writer can still change the record between that read and the write. Revision restoration copies authorized revision fields back to the current record. Stock core REST exposes theme reads, plugin installation and plugin activation state changes. Theme activation/deactivation and plugin version upgrades require a different server API.

## Verification

Run `make -C wordpress lint`, `make -C wordpress test` and `make -C wordpress test-pg`. The disposable Docker acceptance harness uses a local Wippy build with single-hop support and a test-only loopback configuration.
