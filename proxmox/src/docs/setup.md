<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Proxmox VE Setup, API Tokens, and Private CA Trust

Connect a self-hosted Proxmox VE cluster to KickSide over HTTPS using a dedicated, least-privilege API token.

## 1. Create a Dedicated User and API Token in Proxmox VE

1. Open the Proxmox VE web UI and navigate to **Datacenter → Permissions → Users**.
2. Create a dedicated automation user such as `kickside@pve`.
3. Navigate to **Datacenter → Permissions → API Tokens** and click **Add**.
4. Select `kickside@pve`, enter a token ID such as `automation`, and keep **Privilege Separation** checked so the token only receives permissions explicitly granted to it.
5. Copy the generated Token ID (`kickside@pve!automation`) and Token Secret UUID immediately.

## 2. Assign Least-Privilege Proxmox VE Permissions

Navigate to **Datacenter → Permissions → Add → API Token Permission** and assign roles matching your desired access mode:

- **Read-only inspection (`access_mode = read_only`)**: Grant `PVEAuditor` on `/` (or on specific `/nodes/<node>` and `/vms/<vmid>` paths).
- **Guest lifecycle operations (`access_mode = read_write`)**: Grant `PVEAuditor` on `/` plus a scoped role (such as `PVEVMUser` or a custom role with `VM.PowerMgmt`, `VM.Snapshot`, `VM.Clone`, `VM.Backup`, and `Datastore.AllocateSpace`) strictly on the `/vms/<vmid>`, `/pool/<pool>`, and `/storage/<storage>` paths you want KickSide to manage.

Avoid assigning `Administrator` or `root@pam` tokens to automated agents.

## 3. Export the Cluster Root CA Certificate (Recommended)

Every Proxmox VE cluster generates its own private root CA at `/etc/pve/pve-root-ca.pem`. Importing this PEM certificate into KickSide gives you full verified HTTPS without disabling TLS checks:

```sh
cat /etc/pve/pve-root-ca.pem
```

Paste the full `-----BEGIN CERTIFICATE----- ... -----END CERTIFICATE-----` block into **Cluster CA Certificate (PEM)** (`ca_cert_pem`). Never paste private key material into `ca_cert_pem`; the connector rejects any PEM containing `PRIVATE KEY`.

## 4. Configure the Connection in KickSide

Open **Connections → Proxmox VE** and supply:

- **Proxmox VE Base URL (`base_url`)**: HTTPS origin only, for example `https://pve1.lan:8006` or `https://192.168.10.10:8006`. Plain `http://`, embedded credentials, query strings, fragments, and URL paths are rejected.
- **API Token ID (`token_id`)**: Exact `user@realm!tokenname` format, for example `kickside@pve!automation`.
- **API Token Secret (`token_secret`)**: Stored encrypted in KickSide private component context and serialized only as `Authorization: PVEAPIToken=<token_id>=<token_secret>`.
- **Access mode (`access_mode`)**: Leave at `read_only` for monitoring and discovery; switch to `read_write` only when enabling approval-gated operational tools.
- **Cluster CA Certificate (`ca_cert_pem`)**: Optional PEM root CA bundle for self-signed clusters.
- **Skip TLS Verification (`insecure_skip_verify`)**: Defaults to `"false"`. Setting `"true"` is intended solely for isolated homelabs while bootstrapping and emits a `test_connection` security warning.
- **Allowed Nodes (`allowed_nodes`)**: Optional comma-separated list of cluster node names (for example `pve1, pve2`).
- **Allowed VMIDs (`allowed_vmids`)**: Optional comma-separated list of VMIDs and inclusive ranges (for example `100, 101, 200-250`).
- **Request Timeout (`timeout_seconds`)**: String integer between `"5"` and `"120"` (default `"15"`).

Run **Test Connection** to verify `/api2/json/version` connectivity, TLS trust, and visible node count.
