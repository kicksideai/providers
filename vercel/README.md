<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/vercel

Vercel connection provider for KickSide targeting the official **Vercel REST API** (`https://api.vercel.com`).

This module installs independently into a [KickSide](https://kickside.ai) host and serves AI agents, MCP clients, Automation pipelines, and downstream KickSide modules through a typed public contract (`kickside.vercel:client`) — callers never read raw Vercel API tokens, webhook secrets, or environment variable values.

## Quick start

1. Create a scoped API token in **Vercel Dashboard → Account Settings → Tokens** (scoped to the minimum team/account required).
2. In **Connections → Vercel**, configure:
   - **Vercel API token** (`token`): Stored encrypted in private component context; never returned to callers.
   - **Team ID** (`team_id`): Optional Vercel Team ID (for example `team_...`) appended to API requests and verified on connection test.
   - **Access mode** (`access_mode`): `read_only` (default, recommended) or `read_write` (enables approval-gated deployment and env-var mutations).
   - **Allowed project IDs / names** (`allowed_project_ids`): Optional comma-separated allowlist restricting project-scoped reads and writes.
   - **Advanced** (collapsed by default):
     - `webhook_secret`: Optional Vercel webhook secret for constant-time HMAC-SHA1 `x-vercel-signature` verification.
     - `timeout_seconds`: HTTP request timeout in seconds (`5`–`120`, default `15`).

## Agent capabilities and MCP presets

| Capability / Preset | Tools | Scopes | Approval / Confirmation |
| --- | --- | --- | --- |
| **Vercel Reader** (`vercel_reader`) | `VercelGetUser`, `VercelListProjects`, `VercelGetProject`, `VercelListDeployments`, `VercelGetDeployment`, `VercelGetDeploymentEvents`, `VercelListDomains`, `VercelListEnvVars` | `state.read` | Read-only (env values permanently stripped) |
| **Vercel Deployer** (`vercel_deployer`) | All 8 read tools + `VercelRedeploy`, `VercelPromoteDeployment`, `VercelRollbackDeployment`, `VercelCancelDeployment` | `state.read`, `state.write` | `approval.required: true` on all 4 writes + `confirm: true` on promote/rollback |
| **Vercel Operator** (`vercel_operator`) | All 8 read tools + all 5 write tools (including `VercelUpsertEnvVar`) | `state.read`, `state.write` | `approval.required: true` on all 5 writes + `confirm: true` on promote/rollback/upsert |

MCP presets: `kickside.vercel.traits:preset.reader` (8 read tools) and `kickside.vercel.traits:preset.operator` (all 13 tools).

## Automation source

- `kickside.vercel.source:deployments` (`kickside.automation.port`, backed by `kickside.data:pullable` binding `kickside.vercel.source:deployments_source`) — streams Vercel deployment records into release Dashboards, Slack/Teams notifications, and GitHub → Vercel → Sentry → Inbox failure-triage Workflows.

## Hard security invariants

- **Secret-free environment variable inspection:** `list_env_vars` returns ONLY metadata (`id`, `key`, `type`, `target`, `updatedAt`) and **never** returns `value` for any environment variable (`plain`, `encrypted`, `secret`, `sensitive`, or `system`). `upsert_env_var` never echoes submitted values back.
- **Strict HTTPS:443 origin allowlist:** Function-scoped policies deny `http_client.private_ip` and plain `http://` requests, and `url_guard` enforces `https://api.vercel.com` on port `443`, rejects userinfo, fragments, and path traversal, checks responses post-receipt to reject `3xx` and cross-origin redirects, and redacts Bearer tokens and `5xx` upstream bodies.
- **Read-only default & project allowlist:** Connections default to `read_only`. Writes require component `WRITE` ACL, `access_mode == "read_write"`, human approval, and matching `allowed_project_ids` when set.
- **Exact-ID least privilege:** `module_access`, `module_runtime`, `reader_tools`, `deployer_tools`, and `operator_tools` enumerate exact entry IDs with zero `*` wildcards.

### Instance endpoints

| Requirement | Default |
| --- | --- |
| [`kickside.vercel:endpoint_api`](src/_index.yaml) | `https://api.vercel.com` |

## Development

```sh
make -C vercel lockrefresh
make -C vercel lint test
make -C vercel test-pg
```

See [src/README.md](src/README.md) for registry entries, contracts, documentation pages, and security policies.
