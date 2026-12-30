<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# WordPress provider

Connect a self-hosted WordPress site or multisite subsite with a dedicated account and an application password. Use the canonical public HTTPS URL. KickSide stores the password as a Component secret.

WordPress 5.6 or later must have Application Passwords enabled for the site and the account. On the target site, open **Users > your WordPress user > Application Passwords** and create an application password. Paste it into the **Application password** field in the KickSide connection form. The account login password does not work.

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

WordPress checks the connected account’s permissions on each REST call. Use a dedicated Subscriber for public reads or Contributor for post drafts. A WordPress Author can publish their own posts with the KickSide Publisher tools. The provider shows remote capabilities during connection discovery.

Direct tool writes make one mutation attempt per call, with no replay ledger. Another call may create another record. To require review, connect the Inbox Decision block’s approved outcome to a WordPress writer in the workflow. Sync and Automation reserve deliveries and supply the destination reference and version for later updates. For the exact port and version behavior, see the [module README](src/README.md).
