<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Proxmox VE Safety Model, Allowlists, and SSRF Guardrails

Because Proxmox VE runs on private networks, `kickside/proxmox` pairs private-LAN HTTPS connectivity with layered transport, allowlist, approval, and redaction defenses.

## Network and SSRF Protection

- **HTTPS only**: Plain `http://` is blocked both by `url_guard` and by the `deny_plain_http` Wippy security policy.
- **Unix sockets denied**: `deny_unix_socket` blocks all `http_client.unix_socket` access.
- **Cloud metadata permanently blocked**: Even though RFC 1918 LAN targets are permitted for self-hosted clusters, cloud metadata and link-local addresses are blocked at both the URL parser and resolved-IP policy layers (`deny_metadata_http` and `deny_metadata_private_ip`):
  - IPv4 metadata and link-local ranges: `169.254.0.0/16`, `100.100.100.200`, and unspecified `0.0.0.0/8`.
  - Metadata hostnames (with trailing-dot normalization): `metadata.google.internal`, `metadata.azure.internal`, `metadata.goog`, and `instance-data`.
  - IPv6 metadata and embedded IPv4 encodings: `fd00:ec2::254`, `fe80::/10`, `::`, IPv4-mapped `::ffff:0:0/96`, IPv4-compatible `::/96`, IPv4-translated `::ffff:0:0:0/96`, and NAT64 `64:ff9b::/96` and `64:ff9b:1::/48`.
  - Non-canonical numeric IPv4 encodings: integer, hex, octal, and short dotted-numeric literals.
- **Zero redirects**: All 3xx responses, missing response URLs, and cross-origin redirects fail closed with `PERMISSION_DENIED`.

## Connection Scope Guardrails

- **Read-only by default**: Every connection defaults to `access_mode = read_only`. Mutating tools and contract methods are refused server-side unless the caller has component `WRITE` access AND the connection is explicitly set to `read_write`.
- **Node allowlist (`allowed_nodes`)**: When configured, every node read, guest list, storage list, task list, power action, snapshot, clone (both source and `target` node), backup, and dynamic API call is strictly filtered or denied outside `allowed_nodes`.
- **VMID allowlist (`allowed_vmids`)**: Supports exact IDs and inclusive ranges (`100,101,200-250`). Enforced across guest reads, storage volumes, task queries, power actions, snapshots, clones (both source `vmid` and `newid`), backups, and dynamic API calls.

## Approval and Confirmation Gates

- Every write tool (`ProxmoxGuestPower`, `ProxmoxManageSnapshot`, `ProxmoxCloneGuest`, `ProxmoxTriggerBackup`, `ProxmoxStopTask`, `ProxmoxApiMutate`) declares `approval.required: true`, `approval.approve_all: true`, and requires both `state.read` and `state.write` MCP scopes.
- High-impact operations additionally require an explicit `confirm: true` argument:
  - `ProxmoxGuestPower` with `action: stop`, `action: reboot`, or `action: shutdown` with `force_stop: true`
  - `ProxmoxManageSnapshot` with `action: rollback` or `action: delete`
  - `ProxmoxStopTask`
  - `ProxmoxApiMutate`

## Governed Dynamic API Allowlists and Secret Redaction

- **Default-deny route allowlist (`ProxmoxApiRead`)**: Only explicitly allowlisted `GET` routes are permitted (`/version`, `/cluster/{status,resources,tasks,options,nextid,backup,backup/{id},replication,replication/{id},ha/resources,ha/resources/{sid},ha/status/current,backup-info/not-backed-up}`, `/pools`, `/pools/{poolid}`, `/nodes`, `/nodes/{node}/{status,version,time,netstat,rrddata,network,network/{iface},disks/{list,smart,zfs,lvm,lvmthin,directory}}`, `/nodes/{node}/tasks`, `/nodes/{node}/tasks/{upid}/{status,log}`, `/nodes/{node}/storage`, `/nodes/{node}/storage/{storage}/{status,rrddata,content,content/{volume},prunebackups}`, `/nodes/{node}/replication`, `/nodes/{node}/replication/{id}`, `/nodes/{node}/replication/{id}/status`, `/nodes/{node}/{qemu|lxc}`, `/nodes/{node}/{qemu|lxc}/{vmid}/{status/current,config,pending,rrddata,feature,snapshot,snapshot/{snapname}/config,firewall/options,firewall/rules,firewall/rules/{pos},interfaces}`). Every other route — including `/access/*`, `/cluster/config/*`, `/cluster/ha/status/manager_status`, `/nodes/*/certificates`, `/nodes/*/syslog`, `/nodes/*/journal`, `/nodes/*/report`, `/nodes/*/query-url-metadata`, `/nodes/*/storage/*/import-metadata`, `/nodes/*/storage/*/file-restore`, `/nodes/*/vzdump/*`, interactive consoles/VNC/SPICE, QEMU HMP `monitor`, `sendkey`, `remote_migrate`, `cloudinit/dump`, `agent/*`, and all unknown future routes — is denied by default. When `allowed_nodes` or `allowed_vmids` is configured, collection reads are filtered fail-closed, `/cluster/backup-info/not-backed-up` is denied under `allowed_nodes`, `/nodes/{node}/replication/{id}/status` pre-flights `/cluster/replication/{id}` under `allowed_nodes`, and direct `/cluster/backup/{id}`, `/cluster/ha/resources/{sid}`, `/cluster/replication/{id}`, `/tasks/{upid}`, and `/storage/{storage}/content/{volume}` reads fail closed outside configured allowlists.
- **Default-deny route & parameter allowlist (`ProxmoxApiMutate`)**: Only explicitly allowlisted `POST`/`PUT`/`DELETE` routes under `/nodes/{node}/...` are permitted (guest create `POST /nodes/{node}/{qemu|lxc}`, guest config `POST`/`PUT .../config`, guest power `POST .../status/{start,stop,shutdown,reboot,suspend,resume,reset}`, guest ops `PUT .../resize` and `POST .../{clone,migrate,move_disk,move_volume,template}`, guest snapshots `POST .../snapshot`, `PUT`/`DELETE .../snapshot/{snapname}`, `POST .../snapshot/{snapname}/rollback`, guest firewall `POST .../firewall/rules`, `PUT`/`DELETE .../firewall/rules/{pos}`, `PUT .../firewall/options`, storage volume copy/delete `POST`/`DELETE /nodes/{node}/storage/{storage}/content/{volume}`, and task stop `DELETE /nodes/{node}/tasks/{upid}`). Every other mutation — including `/access/*`, `/cluster/*`, `/storage/*`, node-side `oci-registry-pull`, `download-url`, `upload`, `vzdump`, host-control routes, `remote_migrate`, `monitor`, `sendkey`, `agent/*`, and guest deletion — is denied by default. In addition, mutations enforce privileged LXC creation rejection (requires truthy `unprivileged=1` with no conflicting falsy query/body value), backup restore `archive`/`ostemplate` leading `/` paths, traversal, unattributed `archive`/restore `ostemplate` under `allowed_vmids`, or references outside `allowed_vmids`, `target_node`/`target-node` outside `allowed_nodes`, `target-vmid` outside `allowed_vmids`, raw host disk/device paths (including `cdrom`, `volume=/...`, `file=/...`, `import-from=/...`, and any `=/...` property) and cross-VM `import-from` / `base-` / `basevol-` / `<storage>:<vmid>/` / `images/<vmid>/` / PBS `backup/vm/<vmid>/` / `backup/ct/<vmid>/` disk references, and host-escape guest config keys (`hookscript`, `args`, `cicustom`, `lxc.*`, `mpN`, `hostpciN`, `usbN`, `serialN`, `parallelN`, `devN`, `virtiofsN`) across both `query` and `body`.
- **Secret and 5xx redaction**: Guest configurations (`ProxmoxGetGuest`), pending diffs (`/pending` `{ key, value, pending }` rows), task logs (`ProxmoxGetTask`), dynamic API responses, and error messages strip `PVEAPIToken=...`, `PVEAuthCookie=...`, `CSRFPreventionToken`, `Authorization: ...` / `Bearer ...`, private key PEM blocks, and sensitive config keys such as `cipassword`, `password`, `sshkeys`, `secret`, `token`, and `encryption-key`. Upstream 5xx response bodies are never echoed back to callers.
