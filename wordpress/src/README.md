<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# KickSide WordPress

WordPress as a KickSide connection provider for self-hosted WordPress sites
with the REST API enabled (WordPress 5.6 or later, which adds application
passwords).

## What It Declares

| Entry | Kind | Purpose |
|---|---|---|
| `kickside.wordpress.connection:wordpress_connection` | `contract.binding` | Application-password connection (`meta.provider: wordpress`) implementing `kickside.connection:connection`, `kickside.contract:component`, and `kickside.contract:deletable`. |
| `kickside.wordpress.client:api` | `library.lua` | WordPress REST API (`/wp-json/wp/v2`) client: site URL normalization, Basic auth, error mapping, pagination. |
| `kickside.wordpress.client:transport` | `library.lua` | Resolves a connection component into a `Conn`. |
| `kickside.wordpress.content:service` | `library.lua` | The reader and draft-only writer behind the agent tools. |
| `kickside.wordpress.traits:reader` / `:writer` / `:manager` | `agent.trait` | Reader, Draft Writer, and Editor (both) capabilities. |

## Credentials

- `site_url` (required): the site's address. It must use `https`, except for
  a loopback development host. The scheme and host are lowercased, trailing
  slashes and a pasted `/wp-json` or `/wp-json/wp/v2` are removed, and a
  sub-path such as `https://example.com/blog` is kept.
- `username` (required): the WordPress user the application password belongs
  to. Give it the Contributor or Author role to keep the connection unable to
  publish even outside this module.
- `application_password` (required, secret): created under Users, Profile,
  Application Passwords. Sent as HTTP Basic authentication with every request.

## Connection Methods

- `test_connection`: `GET /users/me?context=edit`, which fails with 401 for a
  wrong username or application password.
- `discover_resources`: `GET /types`, returning each REST-visible post type
  as a `wordpress_post_type` row. The list is flat and unpaginated.

## Agent Tools

`WordPressRead` actions: `viewer`, `list_posts`, `get_post`, `list_pages`,
`get_page`, `list_categories`, `list_tags`. Lists take `search`, `status`
(default `publish`), `category`, `tag`, `page` and `limit` (1..100); the next
page comes from `X-WP-TotalPages`. `get_post` and `get_page` take an `id` or a
`slug` and return the content as plain text (default) or `html`, with a word
count.

`WordPressDraft` actions: `create_draft` (title and content required;
`refreshes_post_id` marks a rewrite of an existing post) and `update_draft`
(only for a post that is still a draft or pending review). The payload is a
closed list: title, content, excerpt, slug, categories and tags. The tool
sets the status itself and accepts no status, date or author field, so it
cannot publish, schedule or delete.

## Firewalls

A security plugin or web application firewall in front of WordPress can block
REST calls from servers. A 403 without a WordPress error body, or a 2xx answer
that is not JSON, is reported as a firewall or cache answer so the site owner
can allow the KickSide host.
