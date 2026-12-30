# kickside/google

Google OAuth connections and tools for mail, files, calendars, and documents.

This module installs independently into a [KickSide](https://kickside.ai) host.

## Quick start

In **System → Modules**, select the package from the Wippy Hub and review its
requirements. For CLI dependency setup, run from the host application directory:

```sh
wippy add kickside/google
wippy install
```

Apply host bindings and migrations through the application install plan.
Configure the Google OAuth application, redirect URI, and required scopes; authorize a connection for the services the host exposes.

## Key concepts

Provider registry declarations expose capabilities to the host. Connections
keep user credentials in private context; shared contracts define how agents
and application modules call those capabilities.
Writing through a shared connection needs "Edit this item"; ask the owner of the connection.
See the [registry and API reference](src/README.md) for the module contract.

## Requirements

Wippy 0.3.x; repository validation uses the latest stable Wippy release. Use current Hub dependencies
for the contracts declared by the module.
The standalone harness uses SQLite and declares a PostgreSQL test profile.
Frontend development also uses Node.js 22, npm, and Make.

## Development

From this module directory:

```sh
make lockrefresh
make lint
make test
(cd test && wippy test --profile postgres --set vars.pg_database=kickside_readme_test)
```

Create a dedicated PostgreSQL database before the profile run and drop it
afterward. Set the `pg_host`, `pg_port`, `pg_username`, and `pg_password`
variables in the harness configuration for your test server.
Edit frontend source under `ui/` and run `make build` from this directory;
commit regenerated tracked assets with the source.

## Use

Configure the Google OAuth client in Settings, authorize a connection, and grant the service scopes required by the selected Gmail, Drive, Calendar, Docs, Sheets, Slides, Contacts, Analytics, Search Console, or Google Ads capability. Select the account in the capability picker. Service scopes require consent even when profile sign-in already works.

### Link a Google Drive folder

1. Configure Google OAuth and connect an account with the
   `https://www.googleapis.com/auth/drive.readonly` scope. The account must be
   able to read the folder and its files.
2. Open the target knowledge base and choose **Sync files from a connected app**
   to open **Automations → Data Sync** with that destination selected. You can
   also add a **Data Sync** from **Automations** and choose the knowledge base
   under **Destination**.
3. Select **Google Drive folder** as the source. Pick a connection or use
   **Auto-select default**. Choose **Choose folder** to browse **My Drive** or
   **Shared drives**, or paste a Drive file or folder link or ID. Select
   **Include sub-folders** to sync descendants. The traversal supports up to
   5,000 folders and 64 levels. If the tree is too large or cannot be verified,
   the sync reports an error and skips removals based on that traversal.
4. Choose the schedule and history coverage. **Propagate removed files** is on
   by default. Enable **Reconcile deleted source items** to catch files that disappear from
   the source scope between scans. Save the sync and use its **Run now** and
   history actions in **Automations** to collect files or check delivery.
   Changing the folder or turning off **Include sub-folders** requires
   confirmation and restarts collection for the new scope.
5. In a KB10 knowledge base, search for text from an imported file and select
   **Source** in the document reader to open the original in Drive.

## Reference

- [Module reference](src/README.md)
- [Connector guide](src/docs/guide.md)

### Shared Mailbox Driver

`kickside.google.mailbox` implements all 7 `kickside.mailbox:driver`
contract methods (`describe`, `list_folders`, `search`, `get_messages`,
`get_thread`, `get_attachment`, `changes`) for authorized Google OAuth
connections (`meta.provider: google`, `context_required: [component_id]`).
It supports Gmail search (`from`, `to`, `subject`, `text`, `since`, `before`,
`unread`, `flagged`, `has_attachments`, `label`, `rfc_message_id`, refusing
body-only `body` queries as `unsupported_query`), Gmail `historyId`
incremental sync with `404` expiry recovery, UTF-8 safe body truncation,
pre- and post-decode attachment size caps (up to 25 MiB), and strict caller
ACL + scope enforcement.

### Agent tools

Tool names link to their input/output schemas. Capabilities and the caller’s
resource access determine which tools are available.

| Tool | Selection and paging inputs |
| --- | --- |
| [`GoogleGmailRead`](src/traits/_index.yaml) | `fields`, `max_results`, `page_token` |
| [`GoogleGmailWrite`](src/traits/_index.yaml) | See the operation schema |
| [`GoogleDriveRead`](src/traits/_index.yaml) | `fields`, `max_results`, `page_token` |
| [`GoogleDriveWrite`](src/traits/_index.yaml) | See the operation schema |
| [`GoogleCalendarRead`](src/traits/_index.yaml) | `fields`, `max_results`, `page_token` |
| [`GoogleCalendarWrite`](src/traits/_index.yaml) | See the operation schema |
| [`GoogleSheetsRead`](src/traits/_index.yaml) | `fields`, `max_results`, `page_token` |
| [`GoogleSheetsWrite`](src/traits/_index.yaml) | See the operation schema |
| [`GoogleSheetsImport`](src/traits/_index.yaml) | `spreadsheet`, optional `range` or `sheet`, `dataset {code, title}`, `mode` |
| [`GoogleSlidesRead`](src/traits/_index.yaml) | `fields`, `max_results`, `page_token` |
| [`GoogleSlidesWrite`](src/traits/_index.yaml) | See the operation schema |
| [`GoogleDocsRead`](src/traits/_index.yaml) | `fields`, `max_results`, `page_token` |
| [`GoogleDocsWrite`](src/traits/_index.yaml) | See the operation schema |
| [`GoogleContactsRead`](src/traits/_index.yaml) | `fields`, `max_results`, `page_token` |
| [`GoogleAnalyticsRead`](src/traits/_index.yaml) | `fields`, `limit`, `max_results`, `page_token`, `offset` |
| [`GoogleSearchConsoleRead`](src/traits/_index.yaml) | `site_url`, `row_limit`, `start_row`, `next_start_row` |
| [`GoogleAdsRead`](src/traits/_index.yaml) | `customer_id`, `limit`, `page_size`, `page_token` |
| [`GoogleAdsWrite`](src/traits/_index.yaml) | `action`, `confirm: true` (approval-gated) |

### Read Search Console

Attach the Google Search Console Reader trait and select a Google connection
with **Read Search Console** (`https://www.googleapis.com/auth/webmasters.readonly`).
Reconnect an existing account to grant that optional scope. Use `list_sites`
to get the exact property ID for `query`, `compare_periods`, `list_sitemaps`,
`get_sitemap`, or `inspect_url`. Inspection reports the indexed URL.

The `kickside.google.security:user_security_scope` requirement defaults to
the standard Member scope and composes Google module access, which covers
every Google tool, Search Console, Sheets import and Google Ads included.
A connection must be shared with the person.

Search Analytics pagination returns rows within Google's limits. Period totals
come from dimensionless aggregate queries. The grouped comparison samples up
to 1,000 rows per period, and computes row deltas when both periods return the
key.

### Import a Sheets dataset

Attach the `kickside.google.traits:sheets_importer` trait to the agent. Pair it
with Google Sheets Reader or Google Drive Reader to find the spreadsheet. The
Google connection needs `https://www.googleapis.com/auth/spreadsheets.readonly`
and `https://www.googleapis.com/auth/drive.metadata.readonly`. If the account is
not connected or a Google tool reports missing access, call `ConnectAccount`
with provider `google` and both scopes before making or retrying Google calls.
Wait for consent before continuing. Find a spreadsheet by name with
`GoogleDriveRead` action `list_files` and a `name = 'Sheet name'` query, optionally
filtered to `mimeType = 'application/vnd.google-apps.spreadsheet'`. The
[Drive files.list API](https://developers.google.com/workspace/drive/api/reference/rest/v3/files/list)
accepts the metadata scope for this lookup. The import uses the connection
selected by the trait, or the caller's default accessible Google connection.

The importer trait is hidden from the agent editor by default. Bind
`kickside.google:import_administrator_binding` to a
`kickside.data:definable` implementation and
`kickside.google:import_receiver_binding` to its `kickside.data:loadable`
implementation. The app provides a store that implements
`kickside.data:definable` and `kickside.data:loadable`; here its bindings are
`app.store:administrator` and `app.store:receiver`. Set
`kickside.google:sheets_importer_public` to the YAML boolean `true` after binding
the store. Use these parameters in the host's `kickside/google` dependency:

```yaml
parameters:
  - name: kickside.google:import_administrator_binding
    value: app.store:administrator
  - name: kickside.google:import_receiver_binding
    value: app.store:receiver
  - name: kickside.google:sheets_importer_public
    value: true
```

Use unquoted `true` and `false`, since the string `"false"` is truthy in Lua.
The host owns installation and access grants. Google declares a Data Explorer
source that maps the binding requirements to the contracts, without depending
on Data Explorer or Storage modules.

Call `GoogleSheetsImport` with, for example:

```json
{
  "spreadsheet": "https://docs.google.com/spreadsheets/d/SPREADSHEET_ID/edit",
  "sheet": "Kickside demo sales",
  "dataset": {"code": "demo_sales", "title": "Demo sales"},
  "mode": "replace"
}
```

The first row supplies field labels. Field names use lowercase Latin letters,
digits and underscores. Empty headers and duplicate normalized names fail.
Numbers, booleans and ISO dates retain their types. Mixed columns become text,
and blank cells are nullable. A missing range and sheet selects the first visible
sheet. One values request reads unformatted values and date serials. One
[formats request](https://developers.google.com/workspace/sheets/api/reference/rest/v4/spreadsheets/get)
reads only each cell's number format type over the same resolved range.
DATE cells become ISO dates, and DATE_TIME cells become ISO datetimes before
column inference. Other cells keep their values. Mixed date and number columns
become text with ISO dates. Dates use the original serial's whole day, and
datetimes round fractional seconds and clamp the time to 23:59:59. If the store
has no writable datetime type, datetime columns use dates.

The tool reads the store's type vocabulary and existing fields before defining
new fields. Compatible existing types stay unchanged, including float fields
receiving integers and text fields receiving other values as strings. A type
conflict returns an error naming the field before schema changes or staging.
Columns with no nonblank values keep their existing type. An unchanged schema
omits `columns` from the define request. Existing text fields increase their
supported `max_length` before staging when a later import needs more space.
The field type stays unchanged; an unsupported increase fails before staging.
New string fields use the longest value to set the supported length option,
or use long text when the value exceeds the short string limit.

The tool loads batches under one load and commits once. Replace requests
replacement of all dataset rows. A replacement with no data rows fails before
schema changes or staging, so existing rows stay. Append adds rows, so a
repeated call can add duplicates. A refused commit or a `noop` result returns
a failure. A schema change can remain if a later load fails. The result
contains `dataset {code, title, target}`, `rows`, `fields` and at most five
`preview` rows. The full row set stays inside the import.

On Windows, run `make.bat test` from this module. Set `WIPPY_BIN` to the selected
Wippy executable and `WIPPY_TEST_PORT` to an isolated test port. The adapter
mirrors the Makefile's install and test steps. `make.bat lint` checks this
module's namespaces.

### Host requirements

Bind these exact requirement IDs through the module’s dependency declaration
or Hub plan. Existing explicit bindings take precedence over defaults.

The Drive picker requires host Automation and Widgets versions containing
[port field editor support](https://github.com/kicksideai/kickside/pull/1151).
It stores one `drive_selection` object with an `id` and a `kind` of `file`
or `folder`. Stored `folder_id`, `file_id`, and prefixed choices still load.
Editing a selection on an installed Data Sync requires the scope confirmation
and cursor restart in [kickside #1149](https://github.com/kicksideai/kickside/pull/1149).

The picker uses the selected connection's READ access. Installed Google OAuth
connections implement the OAuth connection contract, so the shared Connection
discovery route cannot dispatch Drive browse or link resolution for them.
The authenticated API router serves both operations at `/api/v1/google/drive-items`.
Google's module access policy includes the endpoint grant. The standard Member
scope composes this policy. The shared `user_security_scope` requirement for
custom groups is owned by [providers #304](https://github.com/kicksideai/providers/pull/304).

| Requirement | Declared default |
| --- | --- |
| [`kickside.google:ui_server`](src/_index.yaml) | Host supplies the value |
| [`kickside.google:api_router`](src/_index.yaml) | `app:api` |
| [`kickside.google:env_storage`](src/_index.yaml) | Host supplies the value |
| [`kickside.google:import_administrator_binding`](src/_index.yaml) | `""` |
| [`kickside.google:import_receiver_binding`](src/_index.yaml) | `""` |
| [`kickside.google:sheets_importer_public`](src/_index.yaml) | `false` (boolean) |
| [`kickside.google:endpoint_drive`](src/_index.yaml) | `https://www.googleapis.com/drive/v3` |
| [`kickside.google:endpoint_sheets`](src/_index.yaml) | `https://sheets.googleapis.com/v4/spreadsheets` |
| [`kickside.google:endpoint_analytics_admin`](src/_index.yaml) | `https://analyticsadmin.googleapis.com/v1beta` |
| [`kickside.google:endpoint_analytics_data`](src/_index.yaml) | `https://analyticsdata.googleapis.com/v1beta` |
| [`kickside.google:endpoint_ads`](src/_index.yaml) | `https://googleads.googleapis.com/v26` |
| [`kickside.google:endpoint_search_console`](src/_index.yaml) | `https://www.googleapis.com/webmasters/v3` |
| [`kickside.google:endpoint_search_console_inspection`](src/_index.yaml) | `https://searchconsole.googleapis.com/v1` |
| [`kickside.google:endpoint_gmail`](src/_index.yaml) | `https://gmail.googleapis.com/gmail/v1/users/me` |
| [`kickside.google:endpoint_contacts`](src/_index.yaml) | `https://people.googleapis.com/v1` |
| [`kickside.google:endpoint_docs`](src/_index.yaml) | `https://docs.googleapis.com/v1` |
| [`kickside.google:endpoint_calendar`](src/_index.yaml) | `https://www.googleapis.com/calendar/v3` |
| [`kickside.google:endpoint_slides`](src/_index.yaml) | `https://slides.googleapis.com/v1/presentations` |
| [`kickside.google:endpoint_authorization`](src/_index.yaml) | `https://accounts.google.com/o/oauth2/v2/auth` |
| [`kickside.google:endpoint_token`](src/_index.yaml) | `https://oauth2.googleapis.com/token` |
| [`kickside.google:endpoint_userinfo`](src/_index.yaml) | `https://www.googleapis.com/oauth2/v2/userinfo` |

## Links

- [KickSide](https://kickside.ai)
- [Module authoring](https://github.com/kicksideai/docs/blob/main/building-modules/index.md)
- [Wippy documentation](https://wippy.ai)
- [Wippy Hub](https://hub.wippy.ai/kickside/google)

## License

[KickSide Community License 1.0](LICENSE). Vendored dependencies retain their own licenses.
