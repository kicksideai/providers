<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/vercel

Connect your Vercel account or team to KickSide to inspect projects, deployments, build logs, custom domains, and environment variable metadata — plus run approval-gated redeploy, promotion, rollback, cancel, and environment variable upsert workflows.

## What this module provides

- **Connection (`kickside.vercel.connection:connection`):** Stores your Vercel API token (`token`) and optional webhook secret (`webhook_secret`) in encrypted private component context (`read_access: admin`). Supports optional `team_id` scoping, `read_only` (default) vs `read_write` mode, and `allowed_project_ids` project allowlisting.
- **Typed client contract (`kickside.vercel:client`):** Exposes 8 read methods (`get_user`, `list_projects`, `get_project`, `list_deployments`, `get_deployment`, `get_deployment_events`, `list_domains`, `list_env_vars`), 5 write methods (`redeploy`, `promote_deployment`, `rollback_deployment`, `cancel_deployment`, `upsert_env_var`), and constant-time HMAC-SHA1 `verify_webhook_signature`.
- **Agent capabilities & MCP presets (`kickside.vercel.traits`):**
  - `vercel_reader` (and `preset.reader`) — 8 read-only inspection tools (`state.read`).
  - `vercel_deployer` — 8 read tools + 4 approval-gated deployment lifecycle tools (`VercelRedeploy`, `VercelPromoteDeployment`, `VercelRollbackDeployment`, `VercelCancelDeployment`).
  - `vercel_operator` (and `preset.operator`) — full read + all 5 approval-gated write tools including `VercelUpsertEnvVar`.
- **Pullable Automation Source (`kickside.vercel.source:deployments`):** Implements `kickside.data:pullable` and registers a `kickside.automation.port` for release Dashboards, Slack/Teams alerts, and GitHub → Vercel → Sentry → Inbox incident Workflows.
- **Built-in documentation (`kickside.vercel.docs`):** Publishes guides under `connectors/vercel/` covering scoped tokens, project allowlists, secret-free env inspection, and rollback automation recipes.

## Security guarantees

- **Zero secret value exposure:** `list_env_vars` strips `value` unconditionally and returns only `{ id, key, type, target, updatedAt }`.
- **Transport hardening:** Every outbound HTTP function enforces `deny_private_http`, `deny_plain_http`, `https:443` on `api.vercel.com`, redirect rejection, Bearer token redaction, and `5xx` body redaction.
- **Explicit confirmation & approval:** All 5 mutating tools declare `approval: { required: true, approve_all: true }`, and `VercelPromoteDeployment`, `VercelRollbackDeployment`, and `VercelUpsertEnvVar` additionally require `confirm: true`.
- **Least-privilege policies:** `module_access`, `module_runtime`, `reader_tools`, `deployer_tools`, and `operator_tools` enumerate exact entry IDs with zero `*` wildcards; tool access is strictly split across `reader_tools`, `deployer_tools`, and `operator_tools` (`intent: tool_access`).
