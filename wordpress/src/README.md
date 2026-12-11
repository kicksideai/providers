# WordPress module

The connection binding is `kickside.wordpress.connection:wordpress_connection`. It declares the application password as a Component secret and authenticates against `/wp/v2/users/me`. Discovery supplies site-qualified type, taxonomy, term and author IDs. The site row includes the account roles, capabilities and available trait groups.

The Reader, Editor, Publisher, Moderator and Administrator traits have separate function grants. Reader calls resolve live Component READ. Mutations resolve live Component WRITE and check the connected WordPress account's capability. Public registry tools can run as building blocks on the approval branch of an Inbox review.

The standalone automation ports cover posts, pages, custom posts, terms, approved comments, media, content creation and media upload. Source refs bind attachments to the same site, connection, record and version. Delivery receipts bind writes to the site, connection, origin, operation and idempotency key, and record the actor and destination result.

Credential-bearing HTTP requests are single hop and use function-scoped deny policies. Publishing creates a fresh item. Stock WordPress has no atomic conditional update for a previously reviewed post.
