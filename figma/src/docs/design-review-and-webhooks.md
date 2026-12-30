<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# Figma Design Review Syncs, Comment Sink, and Webhooks v2 Verification

`kickside/figma` provides three pullable data sources (comments and components reconcile deletions), one at-most-once writable comment sink, and isolated Webhooks v2 verification and normalization helpers.

## Pullable Data Sources (`kickside.data:pullable`)

All three sources enforce ambient `component_id` parity, `allowed_file_keys` scoping, and fixed-width UTC RFC3339NANO versions. File comments and team components declare `reconcile.pull_keys`; project files do not, because Figma cannot list files inside nested folders.

### 1. Figma Project Files (`kickside.figma.source:figma_project_files`)

- Configure either `project_id` (single project) or `team_id` (all projects in a team, falling back to connection `default_team_id`).
- Orders files deterministically by `(last_modified, file_key)` using fixed-width UTC RFC3339NANO timestamps for `source_version` and `watermark_ts` + `seen_at_wm` deduplication.
- Stable `item_key`: `figma:file:<file_key>`.

### 2. Figma File Comments (`kickside.figma.source:figma_file_comments`)

- Configure `file_key` (required; strictly checked against `allowed_file_keys`) and optional `as_md: true`.
- Computes an effective watermark from `max(created_at, resolved_at)` plus the comment resolution flag (`0` or `1`) so resolving an existing comment always emits a strictly newer `source_version`.
- Stable `item_key`: `figma:comment:<file_key>:<comment_id>`.

### 3. Figma Team Components (`kickside.figma.source:figma_team_components`)

- Paginates `GET /v1/teams/{team_id}/components` via `page_size` and Figma's `meta.cursor.after` cursor, with matching paginated `reconcile.pull_keys`.
- Automatically filters out components belonging to files outside `allowed_file_keys`.
- Stable `item_key`: `figma:component:<team_id>:<component_key>`.

## Writable Comment Sink (`kickside.figma.sink:figma_comment`)

- Declares `delivery: at_most_once`, `input_shape: record`, and `operations: { upsert: {} }`.
- Requires `read_write` connection mode and enforces `allowed_file_keys` as an item-scoped non-retriable `invalid_request` failure.
- Enforces `dest_ref` `{ file_key, comment_id }` parity: because Figma comments are immutable after posting, a write that already carries a matching `dest_ref` returns `result: "noop"` without creating duplicate comments.
- If a 2xx `POST /v1/files/{file_key}/comments` response omits a valid `comment_id`, the sink returns `provider_unavailable` with `retriable: true` and `scope: "provider"` so `at_most_once` routes delivery to `UNCERTAIN` with zero automatic duplicate retry.

## Figma Webhooks v2 Verification and Normalization

Figma Webhooks v2 authenticate deliveries by echoing your configured `passcode` inside the JSON webhook payload.

1. Call `kickside.figma.connection:verify_webhook_passcode` with the bound connection and incoming `payload` (or explicit `passcode`). It verifies the passcode in constant time via `crypto.constant_time_compare` against `private_context.webhook_passcode` (or the admin-protected workspace `webhook_passcode` setting on OAuth connections). This function has zero outbound HTTP policies.
2. Call `kickside.figma.connection:normalize_webhook_payload` to strip `passcode` completely, redact any embedded tokens, and extract normalized metadata (`event_type`, `webhook_id`, `event_id`, `file_key`, `file_name`, `timestamp`, `triggered_by`, `comment_id`, `comment_text`). This function is pure and carries zero security policies.
