<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Vercel Connector Overview and Security Model

`kickside/vercel` connects KickSide to the Vercel REST API (`https://api.vercel.com`) using least-privilege scoped tokens, encrypted private component context, project allowlists, and permanent secret redaction for environment variables.

## 1. Creating Scoped Tokens

1. Open **Vercel Dashboard → Account Settings → Tokens**.
2. Create a token scoped strictly to the target **Team** (avoid full-account tokens unless managing personal projects) with an explicit expiration window.
3. In KickSide **Connections → Vercel**, enter:
   - `token` — stored in encrypted private component context (`read_access: admin`); never returned to agents, tools, or logs.
   - `team_id` — optional Vercel Team ID (`team_...`). When set, KickSide appends `teamId` to every team-scoped request and verifies team access via `GET /v2/teams/{teamId}` during `test_connection`.
   - `access_mode` — defaults to `read_only`. Switch to `read_write` only on connections intended for approval-gated deployment or environment variable operations.
   - `allowed_project_ids` — optional comma-separated list of Vercel project IDs (`prj_...`) or project names (`web-prod`).
   - `webhook_secret` *(advanced)* — optional Vercel webhook signing secret stored in encrypted private component context for constant-time HMAC-SHA1 verification of `x-vercel-signature`.
   - `timeout_seconds` *(advanced)* — outbound HTTP timeout (`5`–`120`s, default `15`s).

## 2. Project Allowlists (`allowed_project_ids`)

When `allowed_project_ids` is configured on a connection:

- `list_projects` and `list_deployments` filter results strictly to allowed project IDs/names.
- `get_project`, `list_env_vars`, `promote_deployment`, `rollback_deployment`, and `upsert_env_var` refuse any disallowed `project_id` with `PERMISSION_DENIED` before calling Vercel.
- `get_deployment`, `get_deployment_events`, `redeploy`, and `cancel_deployment` verify that the target deployment belongs to an allowed project before returning details or mutating state.
- `list_domains` requires an explicit, allowed `project_id` and blocks account-wide domain enumeration.

## 3. Secret-Free Environment Variable Inspection

`kickside/vercel` enforces a hard secret-redaction invariant equivalent to Kubernetes Secret denial:

- `VercelListEnvVars` / `client:list_env_vars` passes `decrypt=false` to Vercel **and** projects every returned row strictly to `{ id, key, type, target, updatedAt }`.
- Environment variable `value` fields are **never** returned for any variable type (`plain`, `encrypted`, `secret`, `sensitive`, or `system`).
- `VercelUpsertEnvVar` / `client:upsert_env_var` passes the submitted value to Vercel without ever echoing it back in responses or error details.

## 4. Transport & Webhook Security

- **Origin guard:** Outbound requests are restricted to `https://api.vercel.com` on port `443`. Userinfo (`@`), fragments (`#`), control characters, path traversal (`..`, `%2e`, `%2f`), plain HTTP, and private IP ranges are blocked at both `url_guard` and function-scoped Wippy security policies (`deny_private_http`, `deny_plain_http`).
- **Redirect & 5xx protection:** `3xx` redirects and cross-origin redirects are rejected so Bearer tokens can never leak. Upstream `5xx` bodies are redacted (`[5xx response body redacted]`).
- **Webhook verification:** `client:verify_webhook_signature` verifies `x-vercel-signature` using constant-time HMAC-SHA1 against the connection's stored `webhook_secret` without exposing the secret.
