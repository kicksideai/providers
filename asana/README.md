<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/asana

Asana REST API v1.0 connector for KickSide with OAuth 2.0 (PKCE `S256` and form-encoded client credentials) and Personal Access Token (PAT) connections, admin-validated workspace and project allowlist guardrails, 15 curated agent/MCP tools, secret-isolated HMAC-SHA256 webhook verification and `X-Hook-Secret` handshake handling, 3 pullable sync sources (`asana_projects`, `asana_tasks`, `asana_users`), and an `at_most_once` writable task sink (`asana_task`).

## Features

- **OAuth 2.0 & Personal Access Token Connections:** Supports both `kickside.asana.oauth:provider` (`app.asana.com/-/oauth_authorize` and `app.asana.com/-/oauth_token` using current Asana granular scopes) and `kickside.asana.connection:connection` (PAT connection storing `access_token` and optional `webhook_secret` in encrypted `secret_fields` with `read_access: admin`).
- **Workspace & Project Guardrails:** Enforces tighten-only `access_mode` (`read_only` default or `read_write`), `default_workspace_gid`, `allowed_workspace_gids`, and `allowed_project_gids` from encrypted `private_context` and admin-validated workspace settings (`kickside.asana.oauth`), never trusting user-writable `public_meta`.
- **Curated Read & Approval-Gated Write Tools:** Exposes 11 read-only tools (`state.read`) and 4 approval-gated write tools (`state.read`, `state.write`, `approval: { required: true, approve_all: true }`, `confirm: true`) across 3 layered traits (`asana_reader`, `asana_writer`, `asana_operator`) and 3 MCP presets (`preset.reader`, `preset.writer`, `preset.operator`).
- **Data Sync & Writable Sink:** Pullable `asana_projects`, `asana_tasks`, and `asana_users` sources (`kickside.data:pullable` with `reconcile.pull_keys`, bounded non-bricking cursors, and deterministic `source_version`), plus the `asana_task` writable sink (`delivery: at_most_once`) honoring `UNCERTAIN` semantics on ambiguous post-2xx responses.
- **Webhook Verification & Normalization:** Zero-egress `verify_webhook_signature` (constant-time HMAC-SHA256 hex verification of `X-Hook-Signature` plus `X-Hook-Secret` handshake validation) and pure zero-policy `normalize_webhook_payload`.

## Local Verification

```bash
make -C asana lockrefresh
make -C asana lint
make -C asana test
make -C asana test-pg
```
