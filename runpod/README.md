<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/runpod

RunPod GPU cloud connection provider for KickSide targeting the official **RunPod REST API v2** (`https://api.runpod.io/v2`) with GraphQL fallback (`https://api.runpod.io/graphql`) for GPU catalog pricing.

This module installs independently into a [KickSide](https://kickside.ai) host and serves both AI agents/MCP tools and downstream KickSide modules (such as ML training/serving drivers) through a typed public contract (`kickside.runpod:client`) — callers never read the raw API key.

> **API version note:** RunPod officially retired `https://rest.runpod.io/v1` on November 15, 2026. This provider targets `https://api.runpod.io/v2` exclusively on the `api.runpod.io` HTTPS:443 origin.

## Quick start

1. Create an API key in **RunPod Console → Settings → API Keys**. Prefer a **Restricted Read-Only** key when you only need monitoring and discovery.
2. In **Connections → RunPod**, configure:
   - **RunPod API key** (`api_key`): Stored encrypted in private component context; never returned to callers.
   - **Access mode** (`access_mode`): `read_only` (default, recommended) or `read_write` (permits approval-gated pod lifecycle actions).
   - **Advanced** (collapsed by default):
     - `default_cloud_type`: `SECURE` (default) or `COMMUNITY`.
     - `default_datacenter_id`: Optional preferred datacenter ID (for example `US-TX-3`).
     - `max_hourly_usd`: Optional USD/hr safety guardrail ceiling checked before pod creation (default `0.65`). A value that is not a positive number blocks pod creation only.
     - `timeout_seconds`: HTTP request timeout in seconds (`5`–`120`, default `30`).

## Agent capabilities and MCP presets

| Capability / Preset | Tools | Scopes | Approval |
| --- | --- | --- | --- |
| **RunPod Reader** (`runpod_reader`) | `RunPodListPods`, `RunPodGetPod`, `RunPodListGpuTypes`, `RunPodListEndpoints`, `RunPodListTemplates`, `RunPodListNetworkVolumes` | `state.read` | Read-only (zero credit spend) |
| **RunPod Operator** (`runpod_operator`) | All 6 read tools + `RunPodCreatePod`, `RunPodStartPod`, `RunPodStopPod`, `RunPodTerminatePod` | `state.read`, `state.write` | `approval.required: true` on all 4 mutating tools |

> **Billing warning:** Stopping a pod (`RunPodStopPod`) halts GPU billing, **but stopped pods continue to incur volume disk fees** until terminated with `RunPodTerminatePod`. Terminating a pod is permanent and irreversible.

## Consuming `kickside.runpod:client` from downstream modules

Downstream KickSide modules and drivers can invoke typed RunPod operations without ever handling the raw API key:

```lua
local component = require("component")

local client, err = component.open(connection_id, component.ACCESS.READ, "kickside.runpod:client")
local pods, list_err = client:list_pods({})
```

For mutating operations (`create_pod`, `start_pod`, `stop_pod`, `terminate_pod`), open the connection with `component.ACCESS.WRITE`. The server enforces **both** component `WRITE` access **and** connection `access_mode == "read_write"` inside `kickside.runpod:client` — any mutating call against a `read_only` connection is rejected with `PERMISSION_DENIED`.

## Security guarantees

- **Outbound requests:** Every request goes to the `endpoint_api` origin (REST v2 `/v2/...` and GraphQL `/graphql`). Function-scoped policies deny `http_client.private_ip` and plain `http://` requests.
- **Path & ID validation:** Every `pod_id`, `endpoint_id`, `template_id`, and `volume_id` must match `^[A-Za-z0-9_-]{1,64}$`.
- **Read-only default & cost ceiling:** Connections default to `read_only`, and `create_pod` checks `max_hourly_usd` against supplied or catalog hourly pricing before launching compute.
- **Zero key leakage:** The connection API key, any `rpa_*` token pattern, and any `Bearer ...` token are redacted from all error messages and never returned to callers or logs.
- **Exact-ID least privilege:** `module_access` and `module_runtime` enumerate every entry ID explicitly with zero `*` wildcards.

### Instance endpoints

| Requirement | Default |
| --- | --- |
| [`kickside.runpod:endpoint_api`](src/_index.yaml) | `https://api.runpod.io` |

## Development

```sh
make -C runpod lockrefresh
make -C runpod lint test
make -C runpod test-pg
```

See [src/README.md](src/README.md) for registry entries, contracts, and security policies.
