<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Vercel Deployment Operations and Client Contract

## Agent Capabilities and MCP Presets

`kickside/vercel` splits agent permissions into three role-scoped capabilities and two MCP presets:

| Entry | Role | Tools Included | Policy (`intent: tool_access`) |
| --- | --- | --- | --- |
| `kickside.vercel.traits:vercel_reader` | Inspection | All 8 read tools (`VercelGetUser`, `VercelListProjects`, `VercelGetProject`, `VercelListDeployments`, `VercelGetDeployment`, `VercelGetDeploymentEvents`, `VercelListDomains`, `VercelListEnvVars`) | `kickside.vercel.security:reader_tools` |
| `kickside.vercel.traits:vercel_deployer` | Release Management | All 8 read tools + `VercelRedeploy`, `VercelPromoteDeployment`, `VercelRollbackDeployment`, `VercelCancelDeployment` | `kickside.vercel.security:operator_tools` |
| `kickside.vercel.traits:vercel_operator` | Full Operations | All 8 read tools + all 5 write tools including `VercelUpsertEnvVar` | `kickside.vercel.security:operator_tools` |

MCP presets:
- `kickside.vercel.traits:preset.reader` — 8 read-only tools (`state.read`).
- `kickside.vercel.traits:preset.operator` — all 13 tools (`state.read` + `state.write` on mutations).

## Approval and Explicit Confirmation Gates

Every mutating tool requires **four** independent gates before reaching Vercel:

1. Component `WRITE` ACL on the bound Vercel connection component.
2. Connection `access_mode == "read_write"` (default is `read_only`).
3. Human approval via KickSide Inbox (`meta.approval: { required: true, approve_all: true }`).
4. Project membership in `allowed_project_ids` (when configured).

High-impact production mutations additionally require explicit `confirm: true`:
- `VercelPromoteDeployment` — calls Vercel's `POST /v10/projects/{idOrName}/promote/{deploymentId}` endpoint to shift live production domains to a ready **production-target** deployment (for example a staged production build created with `--skip-domain`). To promote a **preview** deployment to production, use `VercelRedeploy` with `target: "production"` instead.
- `VercelRollbackDeployment` — immediately points production back to a previous deployment.
- `VercelUpsertEnvVar` — creates or updates a project environment variable without echoing its value in the tool response (note: the submitted value passes through tool arguments and approval records; manage high-sensitivity secrets directly in Vercel or restrict operator access).

## Using `kickside.vercel:client` from Lua Modules

Downstream KickSide modules and Workflows can open the typed contract without ever touching raw tokens:

```lua
local component = require("component")

-- Read deployments
local client, err = component.open(connection_id, component.ACCESS.READ, "kickside.vercel:client")
local deps, list_err = client:list_deployments({
    project_id = "prj_web_prod",
    target = "production",
    limit = 10,
})

-- Verify incoming Vercel webhook signature (constant-time HMAC-SHA1)
local check, verify_err = client:verify_webhook_signature({
    payload = raw_request_body,
    signature = headers["x-vercel-signature"],
})
```
