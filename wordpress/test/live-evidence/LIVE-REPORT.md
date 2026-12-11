# WordPress live verification on Wippy v0.3.74a

The official Linux AMD64 Wippy v0.3.74a binary matched the published SHA-256 checksum. KickSide loaded the provider from this branch and used the provider's function-scoped network policies. Stock WordPress 7.2 and MariaDB 11.4 ran in the `kickside-wordpress-v1` Docker Compose project. An HTTPS bridge in an isolated network namespace reached the Docker fixture. KB10 used a deterministic local embedding service. [Wippy release](https://github.com/wippyai/runtime/releases/tag/v0.3.74a)

## Redirect regressions

| Destination | v0.3.74a result |
| --- | --- |
| Private IP and loopback over HTTPS | Both denied. Each receiver saw zero requests. |
| Same host over plain HTTP | Denied. The receiver saw zero requests. |
| Unrelated HTTPS host | The receiver saw one request with no Authorization header. |

The same-origin HTTPS control followed the redirect with the fixture Authorization header. The same regression suite also passed on the provider CI release, v0.3.66a.

## Member-scoped MCP capability matrix

An actual non-admin KickSide member validated both WordPress connections, discovered their resources, and used a separate scoped MCP credential for each connection. The member listed and invoked all 29 tools with each WordPress account.

| WordPress account | Successful | WordPress HTTP 403 | Other failures |
| --- | ---: | ---: | ---: |
| Administrator | 29 | 0 | 0 |
| Author | 17 | 12 | 0 |

| Tools | Administrator | Author |
| --- | --- | --- |
| Read, Content, Terms, Media, Comments, Site, Users | Pass | Pass |
| Draft, Publish, EditContent, AssignTerms, ContentLifecycle, DeleteContent | Pass | Pass on own posts |
| Upload, UpdateMedia, DeleteMedia | Pass | Pass on own media |
| Reply | Pass | Pass on own post with the KickSide Moderator grant |
| CreateTerm, UpdateTerm, DeleteTerm | Pass | HTTP 403 |
| ModerateComment, DeleteComment | Pass | HTTP 403 |
| CreateUser, UpdateUser, DeleteUser | Pass | HTTP 403 |
| SiteAdmin, UpdateSettings, ManagePlugin, ManageNavigation | Pass | HTTP 403 |

## Automations and Inbox

- **WordPress Posts to KB10.** The browser clicked **Resync** in the real Automations screen for the initial post, an edit, and an unpublish. The three resulting requests returned HTTP 200. WordPress post `125` created KB10 document `01a26766-70e0-79c4-acd7-b5b61cdc9d60`. The edit updated that document in place. Unpublishing removed it. The live run exposed a missing `source_version` in the attachment payload, which this branch now supplies. During the final run, a separate Inbox fixture post was deleted between source enumeration and attachment fetch. That item returned 404. All three checks for post `125` passed. [Automations screen](automations-resync.png)
- **Workflow Inbox to WordPress.** The approved outcomes used the Author connection and produced exactly one draft, post `126`, and one published post, post `127`. The API refused both repeated approval decisions. The draft and publish rejection runs each completed with zero matching posts and left their writer pending. [Draft REST record](wordpress-draft.png) · [Published post](wordpress-published.png)

## Verification and cleanup

SQLite and PostgreSQL each passed 51 tests on v0.3.74a. Provider lint checked 196 entries on each engine. SPDX headers passed for all 78 changed WordPress source and fixture files. The WordPress v0.1.0 packaging dry-run completed.

The harness deleted its fixture posts and revoked its temporary application passwords. The WordPress and MariaDB containers and the disposable app and test database were stopped.
