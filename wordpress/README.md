# WordPress provider

Connect a self-hosted WordPress site or multisite subsite with a dedicated account and an application password. Use the canonical public HTTPS URL. KickSide stores the password as a Component secret.

**Released runtime status.** Wippy v0.3.74a lacks policy-enforced `http_client.request_no_redirect`. You can install the package, assign traits and configure a connection. Connection tests, discovery, credentialed reads and writes, Sync sources and sinks, and attachment resolution fail before dispatch. A compatible release must expose the Lua single-hop request, enforce outbound policy on that hop and return redirects without following them.

| KickSide grant | Operations once the runtime supports single-hop HTTP |
| --- | --- |
| Reader | Read content, terms, media, comments and the site catalog. |
| Editor | Create nonpublic content, edit nonpublic records, manage and assign terms, and upload or edit media. |
| Publisher | Publish or schedule content, edit public content, and move content into or out of Trash. |
| Moderator | Reply to and moderate comments. Trashing uses the stock non-forced route and fails if Trash is disabled. |
| Administrator | Read and manage users, settings and plugins, read site health, manage navigation and permanently delete records. |

WordPress checks the connected account’s permissions on each REST call. Use a dedicated Subscriber for public reads or Contributor for post drafts. A WordPress Author can publish their own posts with the KickSide Publisher grant. The provider shows remote capabilities during connection discovery.

Direct tool writes make one mutation attempt per call, with no replay ledger. Another call may create another record. To require review, connect the Inbox Decision block’s approved outcome to a WordPress writer in the workflow. Sync and Automation reserve deliveries and supply the destination reference and version for later updates. For the exact port and version behavior, see the [module README](src/README.md).
