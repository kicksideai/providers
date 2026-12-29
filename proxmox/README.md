<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/proxmox

Proxmox VE API v2 connection provider for KickSide supporting homelab and enterprise self-hosted clusters over HTTPS.

This module installs independently into a [KickSide](https://kickside.ai) host and provides:

- **Typed Service Contract (`kickside.proxmox:client`)** — 10 read operations, 5 curated write operations, and 2 governed dynamic Proxmox VE API v2 operations (`api_read` and `api_mutate`) without ever exposing raw API token secrets to callers.
- **Agent Capabilities & MCP Presets** — `proxmox_reader`, `proxmox_guest_operator`, and `proxmox_operator` traits plus `preset.reader` and `preset.operator` MCP presets.
- **Pullable Automation Sources (`kickside.data:pullable`)** — `proxmox_guests` (complete QEMU/LXC inventory with `reconcile.pull_keys`) and `proxmox_tasks` (cluster/node task delta stream with RFC3339 `backfill_since`).
- **Embedded Documentation** — `wippy.documentation.page` guides under `connectors/proxmox/` covering token creation, private CA trust, SSRF and allowlist guardrails, and operational runbooks.

## Quick start

1. In Proxmox VE (**Datacenter → Permissions → API Tokens**), create a dedicated user and API token (for example `kickside@pve!automation`) with Privilege Separation enabled and grant least-privilege roles (`PVEAuditor` for read-only; add scoped `PVEVMUser` or custom VM/datastore privileges on specific paths only when using `read_write`).
2. Copy the cluster root CA certificate from `/etc/pve/pve-root-ca.pem` on any cluster node (recommended over skipping TLS verification).
3. In **Connections → Proxmox VE**, configure:
   - **Base URL** (`base_url`): HTTPS origin of your Proxmox VE API, e.g. `https://pve.lan:8006` (no path, query, userinfo, or plain HTTP).
   - **API Token ID** (`token_id`): Strict `user@realm!tokenname` format, e.g. `kickside@pve!automation`.
   - **API Token Secret** (`token_secret`): Stored encrypted in private component context; never returned to callers.
   - **Access mode** (`access_mode`): `read_only` (default) or `read_write` (permits approval-gated power, snapshot, clone, backup, task stop, and governed API mutations).
   - **Advanced**:
     - `ca_cert_pem`: Optional PEM CA certificate bundle for private/self-signed PVE clusters.
     - `insecure_skip_verify`: `"false"` (default) or `"true"` for homelab clusters without a trusted CA (emits security warning; prefer `ca_cert_pem`).
     - `allowed_nodes`: Optional comma-separated node allowlist enforced across all reads and writes.
     - `allowed_vmids`: Optional comma-separated VMID and range allowlist (e.g. `100,101,200-250`) enforced across all guest reads and writes.
     - `timeout_seconds`: HTTP timeout in seconds (`5`–`120`, default `"15"`).

## Security guarantees

- **Private-LAN HTTPS with cloud metadata blocking:** Permits self-hosted LAN endpoints over HTTPS while denying plain `http://`, unix sockets, cloud metadata hosts (`169.254.169.254`, `100.100.100.200`, `fd00:ec2::254`, `metadata.google.internal`, `metadata.azure.internal`, IPv4-mapped/NAT64 IPv6 encodings, non-canonical numeric IPv4 literals), and cross-origin/3xx redirects.
- **Strict allowlists & read-only default:** Connections default to `read_only`. Every write requires component `WRITE` access, `access_mode == "read_write"`, human approval, and passes `allowed_nodes` / `allowed_vmids` checks.
- **Governed dynamic API default-deny allowlist & secret redaction:** `proxmox_api_read` and `proxmox_api_mutate` permit only explicitly allowlisted Proxmox VE API v2 routes (blocking credential, ticket, token, TFA, cluster-join, certificate, console-shell, and host-escape endpoints by default), and redact `PVEAPIToken=...`, guest `cipassword`, URL userinfo credentials, secrets, and 5xx upstream bodies.
- **Exact-ID least-privilege policies:** `module_access`, `module_runtime`, `reader_tools`, `guest_operator_tools`, and `operator_tools` enumerate every entry explicitly with zero `*` wildcards.

## Development

```sh
make -C proxmox lockrefresh
make -C proxmox lint test
make -C proxmox test-pg
```

See [src/README.md](src/README.md) for registry namespaces, contracts, and automation ports.
