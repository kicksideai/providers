<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Proxmox VE Operations, Governed API v2, and Automation Sources

Use curated Proxmox VE tools for day-to-day cluster operations, governed dynamic API tools for specialized endpoints, and pullable sources for continuous inventory and audit pipelines.

## Capability Tiers and MCP Presets

- **Proxmox VE Reader (`proxmox_reader` / `preset.reader`)**: Read-only access to cluster status (`ProxmoxClusterStatus`), nodes (`ProxmoxListNodes`, `ProxmoxGetNodeStatus`), QEMU/LXC guests (`ProxmoxListGuests`, `ProxmoxGetGuest`), snapshots (`ProxmoxListSnapshots`), storage pools and content (`ProxmoxListStorage`), tasks and logs (`ProxmoxListTasks`, `ProxmoxGetTask`), and governed GET queries (`ProxmoxApiRead`).
- **Proxmox VE Guest Operator (`proxmox_guest_operator`)**: All 10 read tools plus approval-gated guest lifecycle tools (`ProxmoxGuestPower`, `ProxmoxManageSnapshot`, `ProxmoxCloneGuest`, `ProxmoxTriggerBackup`).
- **Proxmox VE Operator (`proxmox_operator` / `preset.operator`)**: Full superset adding `ProxmoxStopTask` and governed `ProxmoxApiMutate`.

## Recommended Operational Workflows

### Safe Guest Patching with Snapshot Rollback

1. Inspect the target guest with `ProxmoxGetGuest` and check existing snapshots with `ProxmoxListSnapshots`.
2. Create a pre-change snapshot using `ProxmoxManageSnapshot` with `action: "create"` and a descriptive `snapname` such as `pre-upgrade-2026`.
3. Perform maintenance inside the guest, then verify health and recent task logs via `ProxmoxGetTask`.
4. If the upgrade fails, roll back with `ProxmoxManageSnapshot` using `action: "rollback"` and `confirm: true`.

### Governed Dynamic Proxmox VE API v2 Calls

When you need a read endpoint not covered by a curated tool, call `ProxmoxApiRead` with a relative `/api2/json` path:

```json
{
  "path": "/nodes/pve1/qemu/100/rrddata",
  "query": { "timeframe": "hour" }
}
```

For safe guest-level mutations (such as updating guest tags or description) on a `read_write` connection, call `ProxmoxApiMutate` with `confirm: true`:

```json
{
  "method": "PUT",
  "path": "/nodes/pve1/qemu/100/config",
  "body": { "description": "Managed by KickSide automation" },
  "confirm": true
}
```

When `allowed_nodes` or `allowed_vmids` is configured, `ProxmoxApiMutate` requires the target path (and any `target`, `vmid`, or `newid` body fields) to stay strictly inside those allowlists.

## Pullable Automation Sources

### Proxmox VE Guests (`kickside.proxmox.source:proxmox_guests`)

- Emits a complete-coverage inventory (`coverage.mode = "complete"`) of QEMU VMs and LXC containers with deterministic pagination and `reconcile.pull_keys`.
- Supports optional `node`, `guest_type` (`qemu` or `lxc`), and `status` (`running`, `stopped`, or `paused`) filters in port configuration.
- Respects connection-level `allowed_nodes` and `allowed_vmids`.

### Proxmox VE Tasks (`kickside.proxmox.source:proxmox_tasks`)

- Emits an incremental delta stream (`coverage.mode = "delta"`) of cluster or node tasks with fixed-width UTC RFC3339 `source_version` timestamps, a 300-second watermark overlap lookback, and a 24-hour (`86400s`) `starttime` early-stop and server-side `since` pushdown margin (tasks running continuously for longer than 24 hours before finishing after the cursor watermark fall outside the incremental lookback ceiling).
- Accepts an optional RFC3339 `backfill_since` lower bound, optional `node` scope, `typefilter` (for example `vzdump`), and `errors_only: true` for failed-job alerting workflows.
