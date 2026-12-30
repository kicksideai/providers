<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Asana Data Sync Sources, Task Sink, and Webhook Verification

`kickside/asana` integrates with KickSide Data Sync and Automations via three pullable sources, one `at_most_once` writable task sink, and zero-egress webhook verification helpers.

## 1. Pullable Data Sources (`kickside.data:pullable`)

All three sources implement `pull` and `reconcile.pull_keys`, paginate with `limit=100` and an opaque `offset` (`MAX_INTERNAL_PAGES=5` per call; `pull` stops a sweep after `MAX_SWEEP_PAGES=1000`, `reconcile.pull_keys` has no page cap, applies no state or time filters and fails on an offset that does not advance), and emit deterministic `source_version` strings:

- **Asana Projects (`kickside.asana.source:asana_projects`):** Pulls projects from a workspace (`workspace_gid`, optional `archived`, optional `backfill_since`). Item key format is `asana:<workspace_gid>:project:<gid>`, with fixed-width UTC RFC3339NANO `source_version` derived from `modified_at` (falling back to `created_at`).
- **Asana Tasks (`kickside.asana.source:asana_tasks`):** Pulls tasks from a configured `project_gid` or `section_gid` incrementally using Asana's `modified_since` parameter and a bounded `seen_at_wm` tie map so same-second modifications across multi-page sweeps are never dropped. Item key format is `asana:<workspace_gid>:task:<gid>`.
- **Asana Users (`kickside.asana.source:asana_users`):** Streams complete workspace member snapshots (`coverage.mode = "complete"` with `pass_key`, `scope_key`, `final`, and O(1) offset cursors — scaling to workspaces of any size without cursor truncation). Item key format is `asana:<workspace_gid>:user:<gid>`, with a deterministic `sha256:<hex>` content digest `source_version` covering `gid`, `name`, and `email` so KickSide Sync skips unchanged members natively.

Reconcile `pull_keys` sweeps run clean offset traversals without leaking delta `modified_since` watermarks so deleted or removed items are detected accurately. Capacity-scoped `RATE_LIMITED` errors pass straight through as typed RPC errors for engine pacing.

## 2. Writable Task Sink (`kickside.asana.sink:asana_task`)

The `asana_task` sink implements `kickside.data:writable` with `delivery: at_most_once`, `input_shape: record`, and `operations: { upsert: {} }`:

- **Create vs Update:** Requests without `dest_ref` create a new task via `POST /api/1.0/tasks` and return `dest_ref = { entity = "task", workspace_gid = "<gid>", gid = "<gid>" }`. Requests carrying a valid `dest_ref` matching the resolved `workspace_gid` update the task in place via `PUT /api/1.0/tasks/{gid}`.
- **Strict `dest_ref` Parity:** Malformed, undeclared-field, or cross-workspace `dest_ref` objects fail closed immediately as `invalid_request` (`scope = "item"`, `retriable = false`) with zero outbound HTTP calls.
- **`at_most_once` Error Mapping:**
  - Pre-send `read_only`, allowlist (`workspace_not_allowed`, `project_not_allowed`), or `PERMISSION_DENIED` errors map to `permission_denied` (`retriable = false`, `scope = "connection"`).
  - Pre-send expired OAuth or HTTP 401 errors map to `auth_expired` (`retriable = false`, `scope = "connection"`, `auth_expired = true`).
  - Post-2xx ambiguous or malformed mutation responses (or 2xx responses missing a valid task `gid`) map to `provider_unavailable` (`retriable = true`, `scope = "provider"`) so the automation writer transitions the item to `UNCERTAIN` with zero automatic retry.

## 3. Webhook Verification and Normalization

Asana webhooks use a two-step security flow supported directly on `kickside.asana:client`:

- **Handshake (`X-Hook-Secret`):** Call `verify_webhook_signature({ hook_secret = "<header-value>" })`. The handler validates the token format (16-512 printable non-whitespace characters) after checking caller READ access on the connection and returns `response_headers = { ["X-Hook-Secret"] = "<token>" }` to echo in your HTTP 200 handshake response while persisting the secret securely.
- **Event Delivery (`X-Hook-Signature`):** Call `verify_webhook_signature({ payload = raw_body, signature = header_value })`. This zero-egress handler loads `webhook_secret` exclusively from connection `private_context` or admin workspace settings (`settings_admin_read`) and performs constant-time lowercase-hex HMAC-SHA256 verification via `crypto.constant_time_compare`.
- **Payload Normalization:** Call `normalize_webhook_payload({ payload = raw_body })` (pure zero-policy function with zero secret or HTTP access) to parse `{ "events": [...] }` deliveries and empty-events heartbeats into normalized event records.
