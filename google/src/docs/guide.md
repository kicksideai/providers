<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# Google Workspace Connector Guide

Connect Gmail, Google Drive, Calendar, Docs, Sheets, Slides, Contacts, Analytics, Search Console, and Google Ads to KickSide agents, shared Mailbox consumers, Workflows, and Data Sync automations over Google OAuth 2.0.

## Authentication and Scopes

Google uses OAuth 2.0 with offline access and explicit consent managed by the shared OAuth connector (`kickside.oauth:base_connector`). Configure `client_id` and `client_secret` in Settings under Integrations, Google (stored encrypted with `read_access: admin`) or provide `GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET` in environment storage.

Default sign-in scopes stay minimal (`openid`, `userinfo.profile`, `userinfo.email`). Grant only the service scopes required by each capability:

- **Gmail Read and Shared Mailbox Driver**: `https://www.googleapis.com/auth/gmail.readonly` (read messages, threads, labels, attachments, and incremental `historyId` changes without modifying unread state).
- **Gmail Drafts and Write**: `https://www.googleapis.com/auth/gmail.compose` or `https://www.googleapis.com/auth/gmail.modify` (create, update, and delete Gmail drafts; draft operations strictly reject CR/LF/NUL header injection and enforce a 500-recipient limit).
- **Drive, Docs, Sheets, Slides, Calendar, Contacts, Analytics, Search Console**: opt-in read-only or write scopes selected during OAuth authorization.
- **Google Ads**: opt-in `https://www.googleapis.com/auth/adwords` scope (**Manage Google Ads**), paired with a host-configured private `GOOGLE_ADS_DEVELOPER_TOKEN` environment variable.

## Shared Mailbox Driver (`kickside.mailbox:driver`)

`kickside.google.mailbox:driver` binds `kickside.mailbox:driver` with `meta.provider: google` and `context_required: [component_id]`, enabling shared Mailbox capabilities across any authorized Google connection without exposing OAuth tokens.

Implemented driver methods:

- `describe` (`kickside.google.mailbox:describe`): reports the Gmail account address, supported capabilities (`labels: true`, native threads, `server_search: limited` with `unsupported_query: ["body"]`, `changes: true`), `missing_scopes` when granted permissions omit compose or send scopes, and byte/recipient/page limits.
- `list_folders` (`kickside.google.mailbox:list_folders`): lists Gmail system folders (`INBOX`, `SENT`, `DRAFT`, `TRASH`, `SPAM` mapped to canonical roles) and user labels with message and unread counts.
- `search` (`kickside.google.mailbox:search`): executes Gmail search queries combining `from`, `to`, `subject`, `text`, `since`, `before`, `unread`, `flagged`, `has_attachments`, `label`, and `rfc_message_id` with AND semantics (refusing body-only `body` queries cleanly as `unsupported_query`), returning newest-first pages.
- `get_messages` (`kickside.google.mailbox:get_messages`): reads up to 50 messages per call without changing `UNREAD` state, strips HTML scripts and styles when falling back from HTML-only bodies, truncates strictly on UTF-8 character boundaries, and reports missing IDs in `failures`.
- `get_thread` (`kickside.google.mailbox:get_thread`): returns conversation messages sorted oldest-first with cursor pagination.
- `get_attachment` (`kickside.google.mailbox:get_attachment`): validates attachment metadata and enforces `max_bytes` (up to 25 MiB) both before and after base64url decoding.
- `changes` (`kickside.google.mailbox:changes`): tracks incremental folder changes using Gmail `historyId` cursors with idempotent pagination and automatic `404` expired-history recovery emitting a `gap` with `reason: cursor_expired`.

## Security Boundaries

- **Exact-ID access policies**: `kickside.google.security:module_access` and `module_runtime` enumerate exact resource IDs with zero wildcard grants and exclude private secrets and separately gated capabilities (`search_console_reader`, `sheets_importer`).
- **Connection isolation**: every mailbox driver method validates caller `READ` access via `component.validate_access`, confirms `meta.provider == "google"`, hides unauthorized or foreign-provider connections as `NOT_FOUND`, and fails closed when Gmail scopes are missing.
- **Egress protection and secret redaction**: every outbound mailbox HTTP function attaches service-only `deny_private_http` and `deny_plain_http` policies; the shared Google transport scrubs OAuth Bearer tokens and suppresses raw 5xx response bodies.

## Google Ads (REST API v26)

Google Ads shares the same `kickside.google:google` OAuth 2.0 connection and `kickside.google.client:transport` stack as Gmail, Drive, Calendar, Analytics, and Search Console.

### Setup and Credentials

- Authorize a Google OAuth connection with the opt-in **Manage Google Ads** scope (`https://www.googleapis.com/auth/adwords`).
- Provide `GOOGLE_ADS_DEVELOPER_TOKEN` in private host environment storage (`kickside.google:ads_developer_token`, `meta.private: true`). The developer token is never stored in or read from connection `private_context`. Existing Google installations that do not use Google Ads continue working without setting `GOOGLE_ADS_DEVELOPER_TOKEN`.
- Configure optional workspace guardrails under Settings, Integrations, Google (`kickside.google` namespace): `ads_access_mode` (defaults to `read_only`), `ads_default_customer_id`, `ads_login_customer_id` (MCC header), `ads_allowed_customer_ids` (comma-separated 10-digit customer ID allowlist), `ads_max_daily_budget_micros` (positive integer daily budget cap in micros), and `ads_timeout_seconds` (5 to 120 seconds).

### Tighten-Only Safety Guardrails

Workspace administrator settings act as a hard ceiling over optional per-connection `private_context` overrides:

- **Access mode**: when workspace `ads_access_mode` is `read_only`, writes stay blocked even if a connection sets `read_write`. Per-connection settings can only tighten `read_write` to `read_only`.
- **Customer allowlist**: when workspace `ads_allowed_customer_ids` is set, per-connection allowlists are intersected with the workspace allowlist and fail closed on an empty intersection.
- **Daily budget cap**: when both workspace and per-connection `ads_max_daily_budget_micros` are set, the smaller cap applies and is enforced before dispatching any HTTP request.
- **Fail-closed OAuth state**: Google Ads rejects missing, empty, or non-`connected` OAuth states and fails closed on any `get_runtime_context` error.

### Tools, Pullable Sources, and Campaign Control Sink

- **Google Ads Reader (`GoogleAdsRead`)**: gated by `kickside.google.security:ads_reader_access`, supporting `list_accessible_customers`, `get_customer`, `list_campaigns`, `list_ad_groups`, `list_keywords`, `get_campaign_metrics`, and strictly validated read-only `SELECT` `run_gaql_query`.
- **Google Ads Writer (`GoogleAdsWrite`)**: gated by `kickside.google.security:ads_operator_access` with `approval: { required: true, approve_all: true }` and mandatory `confirm: true`, supporting `update_campaign_status`, `update_campaign_budget`, `create_campaign_budget`, and `update_ad_group_status` (`REMOVED` additionally requires `allow_remove: true`).
- **Pullable Data Sync sources**: `google_ads_campaigns` (paginated + `reconcile.pull_keys`), `google_ads_campaign_daily_metrics` (incremental `segments.date` watermark with 3-day trailing attribution lookback and a bounded cursor capped at 256 KiB), and `google_ads_ad_groups` (paginated + `reconcile.pull_keys`).
- **Writable Campaign Control sink**: `google_ads_campaign_control` (`upsert`, `at_most_once`) applies campaign status (`ENABLED` or `PAUSED`) and daily budget updates idempotently with pause-first and enable-budget-first ordering, `partial_mutation` failure reporting, structured pre-send `permission_denied` errors, and `UNCERTAIN` handling on ambiguous 2xx responses.
