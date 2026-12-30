<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# kickside/zoom

Connect Zoom workspaces to KickSide using Zoom REST API v2 with granular OAuth 2.0 (PKCE `S256`), manual access-token connections, least-privilege security policies, secret-isolated webhook signature verification, pullable sync sources, and an at-most-once meeting sink.

## What This Module Provides

- **Authentication & Connection Management:**
  - OAuth 2.0 provider (`kickside.zoom.oauth:provider`) using Zoom granular scopes (`user:read:user`, `meeting:read:list_meetings`, `meeting:read:meeting`, `meeting:read:list_past_participants`, `cloud_recording:read:list_user_recordings`, `cloud_recording:read:list_recording_files`, `webinar:read:list_webinars`, plus optional account-level `user:read:list_users:admin` and write scopes `meeting:write:meeting`, `meeting:update:meeting`, `meeting:delete:meeting`, `meeting:write:registrant`).
  - Manual Bearer / Server-to-Server access-token connection (`kickside.zoom.connection:connection`) with encrypted `access_token` and `webhook_secret_token` fields.
- **Typed Client Contract (`kickside.zoom:client`):**
  - 8 read methods: `get_user`, `list_users`, `list_meetings`, `get_meeting`, `list_recordings`, `get_recording`, `list_past_participants`, `list_webinars`.
  - 4 write methods (guarded by `ACCESS.WRITE`, `access_mode = read_write`, `allowed_host_domains`, and `confirm = true`): `create_meeting`, `update_meeting`, `delete_meeting`, `add_meeting_registrant`.
  - Secret-isolated `verify_webhook_signature` and `create_url_validation_response` plus pure `normalize_webhook_payload`.
- **Agent Traits & MCP Presets:**
  - `zoom_reader` / `preset.reader`: 8 read-only tools for inspecting users, meetings, cloud recordings, transcript metadata, past participants, and webinars.
  - `zoom_scheduler` / `preset.scheduler`: read tools plus approval-gated `zoom_create_meeting`, `zoom_update_meeting`, and `zoom_add_meeting_registrant`.
  - `zoom_operator` / `preset.operator`: full scheduling access plus approval-gated `zoom_delete_meeting`.
- **Data Sources & Writable Sink:**
  - `zoom_meetings`, `zoom_recordings` (automatic 30-day date-window chunking with watermark + `seen_at_wm`), and `zoom_users` (with `reconcile.pull_keys`) pullable sources.
  - `zoom_meeting` (`delivery: at_most_once`, `operations: { upsert: {} }`) writable sink for syncing scheduled meetings safely.

## Quick Setup

1. Install `kickside/zoom` and bind `kickside.zoom:env_storage` and `kickside.zoom.security:user_security_scope`.
2. Configure your Zoom Marketplace OAuth app credentials (`client_id`, `client_secret`, and optional `webhook_secret_token`) under Integrations → Zoom, or create a manual access-token connection.
3. Keep `access_mode` set to `read_only` (the default) for reporting and syncs, or enable `read_write` with optional `allowed_host_domains` restrictions for scheduling workflows.
