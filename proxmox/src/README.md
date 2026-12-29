<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/proxmox

Connect self-hosted Proxmox VE clusters to KickSide over HTTPS using scoped Proxmox VE API v2 tokens (`PVEAPIToken=<user@realm!tokenid>=<secret>`).

## What this module provides

- **Connection (`kickside.proxmox.connection:connection`)** — Credential-backed Infrastructure connection supporting `read_only` (default) and `read_write` modes, private-LAN HTTPS endpoints (`https://host[:port]`), custom private CA certificate (`ca_cert_pem`), optional homelab `insecure_skip_verify`, `allowed_nodes` and `allowed_vmids` scope guardrails, `test_connection`, and paginated `discover_resources`.
- **Typed Client Contract (`kickside.proxmox:client`)** — 10 read operations (`get_version`, `get_cluster_status`, `list_nodes`, `get_node_status`, `list_guests`, `get_guest`, `list_snapshots`, `list_storage`, `list_tasks`, `get_task`), 5 curated write operations (`guest_power`, `manage_snapshot`, `clone_guest`, `trigger_backup`, `stop_task`), plus governed dynamic `api_read` and `api_mutate` endpoints for full Proxmox VE API v2 coverage.
- **Agent Traits & MCP Presets (`kickside.proxmox.traits`)** — `proxmox_reader`, `proxmox_guest_operator`, and `proxmox_operator` traits plus `preset.reader` and `preset.operator` MCP presets, with `approval.required: true` on every mutating tool and `confirm: true` required for destructive operations.
- **Automation Sources (`kickside.proxmox.source`)** — `kickside.data:pullable` sources and `kickside.automation.port` entries for `proxmox_guests` (complete inventory with `reconcile.pull_keys`) and `proxmox_tasks` (RFC3339-backfillable delta task stream).
- **Documentation (`kickside.proxmox.docs`)** — Embedded `wippy.documentation.page` guides covering setup, TLS/SSRF safety model, and operations/automation recipes.

## Registry namespaces

- `kickside.proxmox` — `ns.definition`, dependencies, and `kickside.proxmox:client` contract.
- `kickside.proxmox.client` — `url_guard`, `api`, and `service`.
- `kickside.proxmox.connection` — `connection` contract binding, base lifecycle delegation, and contract method handlers.
- `kickside.proxmox.traits` — 16 tools (10 read, 6 approval-gated write), 3 agent traits, and 2 MCP presets.
- `kickside.proxmox.source` — `proxmox_guests` and `proxmox_tasks` pullable sources and automation ports.
- `kickside.proxmox.docs` — Embedded operational guides under `connectors/proxmox/`.
- `kickside.proxmox.security` — Exact-ID `module_access`, `module_runtime`, split `reader_tools` / `guest_operator_tools` / `operator_tools` (`intent: tool_access`), secret context policies, private-LAN HTTPS egress, and fail-closed plain-HTTP / unix-socket / cloud-metadata deny policies.
