# KickSide WordPress

Bind `kickside.wordpress.connection:wordpress_connection` to a canonical public HTTPS WordPress site or multisite subsite. Enter a username and application password. The password is a Component secret. The member-scope requirement defaults to platform Members. Assign the individual tool grants for Reader, Editor, Publisher, Moderator and Administrator as needed. WordPress authorizes each REST operation for the connected account.

Wippy v0.3.66a and v0.3.74a can register the connection, traits and ports. The provider requires a policy-enforced single-hop request because the ordinary HTTP client forwards Basic Authorization on HTTPS redirects to another port or a subdomain. With either release, connection validation, discovery, remote tools, Sync and attachments fail before HTTP dispatch.

The runtime must export and type `http_client.request_no_redirect(method, url, options)` with the same options and response shape as `http_client.request`. It must enforce the request URL, resolved address and connected peer policies before sending the initial request, and return any 3xx response directly without issuing a follow-up. This lets the provider tell users to correct the canonical site URL. The provider puts the application password in Basic Authorization and rejects URL userinfo and credential material in the request URL.

## Tools and workflow

Reader browses WordPress content and the site catalog. Editor creates or updates nonpublic content, manages terms and uploads or edits media. Publisher can publish, schedule, edit public records and move posts to or from Trash. Moderator can reply, approve, unapprove, mark spam or use the stock non-forced comment Trash route. Administrator manages navigation, settings, users, plugins and permanent deletion. Users, settings, plugin inventories and site health have dedicated Administrator read tools.

A direct tool write is a single attempt and has no replay ledger. Repeating a create call can create another record. To review a proposal, place the writer on the approved edge of a Workflow Inbox Decision block. The rejected edge should end or branch elsewhere.

Term assignment has its own tool and sink. To version-check a custom taxonomy assignment, read the record with `content_read`, `edit_context: true` and the selected `taxonomy`, then pass the returned version to `term_assign`. Use the Administrator navigation tool for classic menus, menu items and block navigation.

Stock REST mutations are non-atomic. The version hash catches changes observed before the write, but concurrent changes can still land between the read and the mutation. This includes edits and term assignments limited to nonpublic content. Workflows that require atomic compare-and-write cannot use these stock REST operations. Stock WordPress REST also lacks theme activation and plugin version-upgrade operations.

## Automation

Posts, pages, custom post types, terms, media and approved comments are available as pullable sources. They return provenance and external versions. Attachment resolution verifies the bound site and record version, and checks public visibility before materializing content.

The four at-most-once sinks create immutable drafts, upsert nonpublic content, upload media or assign terms. Automation owns admission, uncertain delivery and committed destinations. Content upsert uses the supplied destination and version after checking its origin, site and connection. Draft and media sinks keep a supplied destination and return `noop`. Term assignment uses the input version for a new destination and the committed version for subsequent updates to that record and taxonomy. The provider returns destination references and failure metadata through the writable contract.
