<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# Google Workspace Connector Guide

Connect Gmail, Google Drive, Calendar, Docs, Sheets, Slides, Contacts, Analytics, and Search Console to KickSide agents, shared Mailbox consumers, Workflows, and Data Sync automations over Google OAuth 2.0.

## Authentication and Scopes

Google uses OAuth 2.0 with offline access and explicit consent managed by the shared OAuth connector (`kickside.oauth:base_connector`). Configure `client_id` and `client_secret` in Settings under Integrations, Google (stored encrypted with `read_access: admin`) or provide `GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET` in environment storage.

Default sign-in scopes stay minimal (`openid`, `userinfo.profile`, `userinfo.email`). Grant only the service scopes required by each capability:

- **Gmail Read and Shared Mailbox Driver**: `https://www.googleapis.com/auth/gmail.readonly` (read messages, threads, labels, attachments, and incremental `historyId` changes without modifying unread state).
- **Gmail Drafts and Write**: `https://www.googleapis.com/auth/gmail.compose` or `https://www.googleapis.com/auth/gmail.modify` (create, update, and delete Gmail drafts; draft operations strictly reject CR/LF/NUL header injection and enforce a 500-recipient limit).
- **Drive, Docs, Sheets, Slides, Calendar, Contacts, Analytics, Search Console**: opt-in read-only or write scopes selected during OAuth authorization.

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
