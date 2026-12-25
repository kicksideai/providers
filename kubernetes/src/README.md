<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/kubernetes module reference

## Registry namespaces

- `kickside.kubernetes` — `ns.definition`, dependencies (`kickside/component`, `kickside/connection`, `kickside/contract`), `api_router` / `ui_server` requirements, `ui_fs`, `ui_static`, and `connect_view` (`kickside-kubernetes-connect`).
- `kickside.kubernetes.client` — RFC-1123/URL/kind validator (`validate`), HTTPS/TLS Kubernetes REST client (`kube`), and connection-scoped ACL/allowlist executor (`service`).
- `kickside.kubernetes.connection` — `contract.binding` implementing `kickside.contract:component`, `kickside.connection:connection`, and `kickside.contract:deletable`.
- `kickside.kubernetes.api` — Authenticated `POST /kubernetes/test-connection` route used by the setup UI before saving.
- `kickside.kubernetes.security` — Exact-ID `module_access` & `module_runtime` policies (zero `*` wildcards), `secret_context_dispatch`, `secret_context_read`, `deny_plain_http`, and `allow_cluster_private_http` (`service_only: true`).
- `kickside.kubernetes.traits` — 7 read tools, 3 confirmation-gated write tools (`approval: { required: true, approve_all: true }`), public traits (`k8s_reader`, `k8s_operator`), and MCP presets (`preset.reader`, `preset.operator`).

## Contracts

- `kickside.connection:connection`: `get_status`, `test_connection`, `discover_resources`
- `kickside.contract:component`: `get_status`
- `kickside.contract:deletable`: `delete`
