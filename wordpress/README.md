# KickSide WordPress

Connect a self-hosted WordPress site or multisite subsite using a WordPress username and an application password. Paste the canonical public HTTPS site URL, including the subsite path. Create an application password in **Users → Profile → Application Passwords** for a dedicated account. KickSide stores it in the encrypted Component secrets document. Revoking it in WordPress disables the connection.

The runtime must expose `http_client.request_no_redirect`. The connector fails closed before sending credentials if the runtime lacks that primitive. Credential-bearing requests use a ten-second ceiling, a 4 MiB response limit, and function-scoped policies that deny cleartext HTTP and private addresses. Redirect responses require correcting the configured URL.

## Agent and MCP access

Assign the specific policy and trait, and bind the selected connection. A mutation also requires live Component WRITE access. The site connection details and discovery root report the WordPress account's roles and capabilities. WordPress applies per-object checks such as ownership, and the connector checks the required account capabilities before sending mutations.

| Trait | Surface | WordPress requirements |
| --- | --- | --- |
| Reader | List, search, and get posts, pages and REST-exposed custom types. Read revisions, terms, media, comments, users, site settings and health, registered types and statuses, menus, navigation, plugins and themes. Content has plain text and rendered HTML. The edit context exposes raw content when WordPress authorizes it. | An authenticated account. The edit context and revisions require permission to edit the target. Unapproved comment listing requires `moderate_comments`. Settings require `manage_options`, health requires `view_site_health_checks` or `manage_options`, and plugins require `activate_plugins`. A public user listing omits roles and email. An authorized directory listing can include roles, and the account can introspect its own capabilities. |
| Editor | Create content as a new draft, pending review, or private. Set title, content, author, excerpt, slug, featured media, template, parent, sticky, and category/tag IDs when the content type supports those fields. Create terms and upload media. | The post type's create capability, normally `edit_posts` or `edit_pages`. Private content also needs the type's publish capability. Changing the author or making a post sticky requires the type's edit-others capability. Terms need the taxonomy's `edit_terms` capability. Media needs `upload_files` and read access to the KickSide upload, or a public HTTPS file URL. |
| Publisher | Create a new published item or schedule a new item using an explicit UTC date. A published receipt includes the site URL of the post when WordPress returns a same-site URL. | The post type's create and publish capabilities. A standard WordPress Author can publish their own posts and cannot create pages. |
| Moderator | Reply to a comment on a specified post. | `moderate_comments` plus the WordPress permissions for commenting on the post. |
| Administrator | Create users with a generated login password, delete users with content reassignment, install plugins from WordPress.org by slug, and activate or deactivate installed plugins. | `create_users`, `promote_users` for an explicitly chosen role, `delete_users`, `install_plugins`, or `activate_plugins`, depending on the tool. |

For suggest-only work, grant the agent Reader and place the write tool on the approval branch of the generic Inbox Review Block. Bind the connection in the writer's Block configuration and give the workflow execution identity the matching tool grant and Component WRITE. Pass an immutable reviewed payload and a stable proposal ID and idempotency key. Rejection and timeout branches end without a writer. Direct tool credentials can call only their granted tools. Media inputs are limited to 4 MiB and the allowed image, PDF, text, audio, and video formats. User tools never return emails, passwords, or application passwords.

## Automations

Use the generic Data Sync form to select a WordPress source and a destination. Enable deletion reconciliation when the destination supports it.

- **Posts** and **Pages** sync published, non-password-protected content as versioned text attachments. Incremental sync overlaps the modified-time watermark and hashes content to distinguish same-second changes. A complete reconciliation pass removes unpublished, deleted, and protected records.
- **Custom Posts** pulls public content from the selected REST-exposed `wp/v2` type. **Terms** snapshots one REST-exposed taxonomy. **Comments** snapshots approved comments with IDs and text. **Media** snapshots attachment metadata and fetches bounded same-site files when WordPress exposes a compatible file link.
- **Create WordPress Draft**, **Create WordPress Content**, and **Upload WordPress Media** accept at-most-once record deliveries. Content upsert creates a fresh item for each proposal revision. Uploads may use a readable KickSide upload or a public HTTPS URL. Destinations reserve a receipt before sending, replay a confirmed result, reject changed input under the same key, and retain uncertain sends for investigation.

### Stock REST boundaries

Stock WordPress ignores conditional write headers for post updates. Existing-record edits and status transitions, revision restoration, term reassignment on an existing record, comment moderation transitions, and metadata and settings updates require an upstream atomic precondition to meet this connector's update contract. These operations are unavailable. Trash, restore and permanent content, term, media and comment deletion are also unavailable. The stock themes route supports reads, and the plugins route supports installation and activation state changes. Theme writes, plugin version updates and WordPress.com OAuth are outside the current surface.

## Verification

Run `make -C wordpress lint`, `make -C wordpress test`, and `make -C wordpress test-pg` from the providers root. The Docker acceptance harness uses a disposable WordPress account and a test-only loopback overlay. The production module has no loopback override.
