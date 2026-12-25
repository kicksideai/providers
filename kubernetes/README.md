<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/kubernetes

General-purpose Kubernetes cluster connection provider for KickSide with a guided setup UI (`kickside-kubernetes-connect`), strict namespace/RBAC/input safety, **hard-deny on Kubernetes `Secret` resources**, 7 read-only inspection tools, and 3 confirmation-gated mutating tools.

This module installs independently into a [KickSide](https://kickside.ai) host.

## Quick start

In **Connections → New → Kubernetes**:

1. **Paste Kubeconfig** (recommended) — paste a YAML or JSON kubeconfig; KickSide extracts the API URL, bearer token, cluster CA certificate, and default namespace client-side in your browser. If multiple contexts exist, pick one from the dropdown.
2. **Manual (API URL + Token)** — enter the cluster HTTPS API server URL, a ServiceAccount bearer token, and the default namespace (`default`).
3. **Advanced settings** (collapsed by default) — optional Cluster CA certificate (PEM), `Allowed Namespaces` scope restriction, request timeout (default `30s`), default log tail lines (default `200`, max `2000`), and `Skip TLS Verification` (default `false`; dev self-signed clusters only).
4. Click **Test Connection** to verify reachability (shows Kubernetes version and namespace count), then **Save & Connect**.

### Minimal read-only ServiceAccount RBAC example

```yaml
apiVersion: v1
kind: ServiceAccount
metadata:
  name: kickside-reader
  namespace: default
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: kickside-reader
rules:
  - apiGroups: [""]
    resources: ["namespaces", "pods", "pods/log", "services", "events", "configmaps", "nodes"]
    verbs: ["get", "list"]
  - apiGroups: ["apps"]
    resources: ["deployments", "statefulsets", "daemonsets"]
    verbs: ["get", "list"]
  - apiGroups: ["batch"]
    resources: ["jobs", "cronjobs"]
    verbs: ["get", "list"]
  - apiGroups: ["networking.k8s.io"]
    resources: ["ingresses"]
    verbs: ["get", "list"]
```

To enable `K8sScaleDeployment`, `K8sRestartDeployment`, and `K8sDeletePod`, grant `patch` on `apps/deployments` and `delete` on `pods` in the target namespaces only. Never grant access to `secrets`.

## Agent capabilities and MCP presets

| Capability / Preset | Tools | Scopes | Approval |
| --- | --- | --- | --- |
| **Kubernetes Reader** (`k8s_reader`) | `K8sListNamespaces`, `K8sListPods`, `K8sGetPodLogs`, `K8sListDeployments`, `K8sListServices`, `K8sListEvents`, `K8sDescribeResource` | `state.read` | Read-only |
| **Kubernetes Operator** (`k8s_operator`) | All 7 Reader tools + `K8sScaleDeployment`, `K8sRestartDeployment`, `K8sDeletePod` | `state.read`, `state.write` | `approval.required: true` on all 3 mutating tools |

## Security guarantees

- **Hard-deny on `Secret` resources:** No tool can list, read, describe, or return Kubernetes `Secret` objects or values.
- **Namespace allowlisting:** When `allowed_namespaces` is configured, every read and write operation rejects namespaces outside the list.
- **Strict input & URL validation:** RFC-1123 DNS-label validation on every namespace, resource name, and container name; HTTPS-only `api_url` taken exclusively from stored connection config; cloud metadata (`169.254.169.254`) and plain `http://` blocked; path traversal (`..`, `/`, `?`, `#`, `%`) rejected.
- **Private cluster networking:** Scoped `service_only: true` policy permits private cluster RFC-1918 API addresses only inside Kubernetes client functions.
- **Zero credential leakage:** Tokens and CA material are stored encrypted (`secret_fields: [token]`) and redacted from every error message.

## Development

```sh
make -C kubernetes lockrefresh
make -C kubernetes typecheck test-ui build
make -C kubernetes lint test
make -C kubernetes test-pg
```

See [src/README.md](src/README.md) for registry entries, contracts, API routes, and tool schemas.
