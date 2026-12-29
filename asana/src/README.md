<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/asana

Connect your Asana workspaces to KickSide for project and task inspection, approval-gated task creation and updates, comment posting, webhook signature verification, and automated data synchronization.

## What this module provides

- **OAuth 2.0 Provider (`kickside.asana.oauth:provider`):** Standard Asana OAuth 2.0 authorization with PKCE (`S256`) and form-encoded client credentials (`client_secret_post`) using Asana's current least-privilege granular scopes (`workspaces:read`, `projects:read`, `tasks:read`, `tasks:write`, `stories:read`, `stories:write`, `users:read`, `tags:read`, plus optional `projects:write`), alongside admin-validated workspace guardrails (`access_mode`, `default_workspace_gid`, `allowed_workspace_gids`, `allowed_project_gids`, `timeout_seconds`, `webhook_secret`).
- **Personal Access Token Connection (`kickside.asana.connection:connection`):** Direct connection binding storing `access_token` and optional `webhook_secret` in encrypted private component context (`read_access: admin`).
- **Typed Client Contract (`kickside.asana:client`):** Exposes 11 read methods (`get_me`, `list_workspaces`, `list_projects`, `get_project`, `list_sections`, `list_tasks`, `search_tasks`, `get_task`, `list_task_stories`, `list_users`, `list_tags`), 4 write methods (`create_task`, `update_task`, `add_comment`, `add_task_to_project_section`), secret-isolated `verify_webhook_signature`, and pure zero-policy `normalize_webhook_payload`.
- **Agent Capabilities & MCP Presets (`kickside.asana.traits`):**
  - `asana_reader` / `preset.reader` — 11 read-only workspace, project, section, task, story, user, and tag tools (`state.read`).
  - `asana_writer` / `preset.writer` — 11 read tools plus approval-gated task creation, task updates, and comment posting (`AsanaCreateTask`, `AsanaUpdateTask`, `AsanaAddComment`).
  - `asana_operator` / `preset.operator` — full read access plus all 4 approval-gated write tools including `AsanaAddTaskToProjectSection`.
- **Automation Sources & Writable Sink (`kickside.asana.source`, `kickside.asana.sink`):** Pullable `asana_projects`, `asana_tasks`, and `asana_users` sources (`kickside.data:pullable` with `reconcile.pull_keys`), plus the `asana_task` writable sink (`kickside.data:writable`, `delivery: at_most_once`).
- **Embedded Documentation (`kickside.asana.docs`):** Guides under `connectors/asana/` covering OAuth/PAT setup, safety guardrails, sync sources, task sink semantics, and webhook verification.

## Security guarantees

- **Admin-only policy trust boundary:** `access_mode`, `default_workspace_gid`, `allowed_workspace_gids`, `allowed_project_gids`, `timeout_seconds`, and `webhook_secret` are read exclusively from encrypted `private_context` and admin-validated `kickside.settings:settings` (never from user-writable `public_meta`), failing closed on any settings error or non-transient context error.
- **Pinned HTTPS:443 egress:** Outbound HTTP requests are pinned strictly to `https://app.asana.com/api/1.0/` via `url_guard` and `provider_http_egress_policy`, with private/loopback/CGNAT/IMDS/IPv6 blocking, 3xx redirect refusal, `reply.url` parity checks, 10 MiB response cap, and 5xx body suppression.
- **Exact-ID least-privilege policies:** `module_access`, `module_runtime`, `reader_tools`, `writer_tools`, and `operator_tools` enumerate exact entry IDs with zero `*` wildcards and zero tool shadowing. `settings_admin_read` is attached exclusively to zero-egress `verify_webhook_signature`.
