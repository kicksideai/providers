# kickside/google

Google as a KickSide OAuth connection provider: Gmail, Drive, Calendar, Docs,
Sheets, Slides, Contacts, Analytics, Search Console, and Google Ads.

This module declares the OAuth provider and implements service transports,
source/sink ports, and agent tools. The shared OAuth module owns authorization:
it discovers the provider entry by `meta.oauth_provider` and drives it through
the shared `kickside.oauth:base_connector`.
Adding a provider is a module like this one, not an edit to oauth.

## What it declares (`kickside.google` namespace)

| Entry | Kind | Purpose |
|---|---|---|
| `google` | `registry.entry` (`meta.oauth_provider: google`) | The provider: Google's authorize/token/userinfo endpoints, scopes, and the connector/component contracts to use. |
| `client_id` / `client_secret` | `env.variable` | OAuth client credentials, read from `GOOGLE_CLIENT_ID` / `GOOGLE_CLIENT_SECRET`. |
| `ads_developer_token` | `env.variable` (`meta.private: true`) | Optional Google Ads developer token (`GOOGLE_ADS_DEVELOPER_TOKEN`), required only for Google Ads operations. |
| `setting_client_id` / `setting_client_secret` | `registry.entry` (`kickside.settings:definition`) | Encrypted admin-editable OAuth client credentials. These override env variables when set. |
| `setting_ads_*` | `registry.entry` (`kickside.settings:definition`) | Admin-controlled Google Ads workspace guardrails (`ads_access_mode`, `ads_default_customer_id`, `ads_login_customer_id`, `ads_allowed_customer_ids`, `ads_max_daily_budget_micros`, `ads_timeout_seconds`). |
| `env_storage` | `ns.requirement` | Host-supplied env store that resolves the credentials. |

## Configuration

Preferred: set credentials in KickSide Settings. They are stored as encrypted
secret settings under the `kickside.google` namespace:

- `client_id`
- `client_secret`

Fallback: set the host environment variables:

```
GOOGLE_CLIENT_ID=<google oauth client id>
GOOGLE_CLIENT_SECRET=<google oauth client secret>
```

The OAuth callback (`<host>/api/public/oauth/callback`) must be an authorized
redirect URI on the Google client (Google Cloud Console).

## Scopes

The default Google connection requests only sign-in/profile/email scopes:

- `openid`
- `https://www.googleapis.com/auth/userinfo.profile`
- `https://www.googleapis.com/auth/userinfo.email`

Service access is opt-in through `available_scopes`. Gmail, Drive, Calendar,
Docs, Sheets, Slides, Contacts, Analytics, Search Console, and Google Ads scopes are advertised by the
provider so the shared connection picker can request only what an automation
needs.

Select **Read Search Console** (`https://www.googleapis.com/auth/webmasters.readonly`)
to grant the optional Search Console scope, or **Manage Google Ads**
(`https://www.googleapis.com/auth/adwords`) for Google Ads. Reconnect an existing account to add them.

Existing Google connections that were created with only the default sign-in
scopes remain authenticated, but they cannot use service APIs until the user
reauthorizes the connection and grants the required service scopes.

## Shared Mailbox Driver (`kickside.google.mailbox`)

`kickside.google.mailbox:driver` binds the shared `kickside.mailbox:driver`
contract with `meta.provider: google` and `context_required: [component_id]`.
It implements all 7 canonical mailbox operations:

- `describe` — account address, Gmail capabilities (`labels`, native threads,
  `server_search: limited` with `unsupported_query: ["body"]`, `changes`), missing write/compose scopes, and size/page limits.
- `list_folders` — Gmail system folders (`INBOX`, `SENT`, `DRAFT`, `TRASH`,
  `SPAM` mapped to canonical roles) and user labels with message/unread counts.
- `search` — Gmail search combining supported query fields with AND semantics
  (refusing body-only `body` queries as `unsupported_query`), newest-first ordering, and opaque cursor pagination.
- `get_messages` — reads messages without modifying `UNREAD` state, extracts and
  sanitizes MIME/HTML bodies with UTF-8 boundary truncation, and reports missing
  IDs in `failures`.
- `get_thread` — lists thread messages oldest-first with cursor pagination.
- `get_attachment` — enforces `max_bytes` (up to 25 MiB) both before download
  and after strict base64url decoding.
- `changes` — incremental folder sync via Gmail `historyId` cursors with
  idempotent pagination and automatic `404` expired-history recovery (`gap`
  with `reason: cursor_expired`).

Every mailbox driver entrypoint validates caller `READ` access through
`component.validate_access`, confirms `meta.provider == "google"` (hiding
unauthorized or foreign connections as `NOT_FOUND`), fails closed when Gmail
scopes are missing, and attaches service-only `deny_private_http` and
`deny_plain_http` egress policies.

## Agent Traits

The module ships agent traits for Gmail, Drive, Calendar, Docs, Sheets, Slides,
Contacts, Analytics, Search Console, and Google Ads. Each trait uses the `kickside-google-picker`
configuration component in the agent editor:

- Select a specific Google connection to pin the trait to that account.
- Leave the picker on auto-select to use the actor's default accessible Google
  connection.

Tools read the selected `connection_id` from trait context. The model-facing tool
schemas do not expose raw connection component IDs.

Of a calendar event marked private or confidential, the calendar tools give only
the time and "Private event", to its owner too; a text search and the source
"Google Calendar upcoming events" leave it out, and what a sync stored earlier stays.

Enable the **Google Search Console Reader** policy and attach the trait to use
`GoogleSearchConsoleRead`. Discover property IDs with `list_sites`, read Search
Analytics with `query` or `compare_periods`, read submitted sitemaps with
`list_sitemaps` or `get_sitemap`, and check Google's indexed URL with `inspect_url`.

## Customizing

- **Scopes** — edit `available_scopes` / `default_scopes` on the `google` entry.
- **Credentials storage** — prefer encrypted settings; override the
  `env_storage` requirement when depending on this module only if a different env
  router is required.
- **Connector** — all flow mechanics live in `kickside/oauth`; this module supplies
  Google's endpoints and context values, then calls the shared connector from
  its service adapters.

## Dependencies

`kickside/oauth` (the connector + component contracts and the discovery it plugs
into).

Google authorization requests offline access and explicit consent. The transport
reads tokens through the shared OAuth connection for each API request. On an
API 401 it passes the rejected token to that same connection and retries the
request once with the returned token. A second 401 or a failed refresh returns
an error; a 403 does not trigger refresh.
