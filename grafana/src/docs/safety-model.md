<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Grafana Connector Safety Model and Trust Boundaries

The `kickside/grafana` provider follows KickSide least-privilege, fail-closed, and zero-trust-on-public-metadata invariants across every connection method, tool, source, sink, and webhook handler.

## Admin-Only Configuration Trust Boundary

- **Never trusts `public_meta`:** All operational configuration (`base_url`, `service_account_token`, `webhook_secret`, `org_id`, `access_mode`, `allowed_datasource_uids`, `allowed_folder_uids`, `max_query_range_seconds`, `max_silence_duration_seconds`, and `timeout_seconds`) is read strictly from encrypted admin-protected `private_context` and admin-writable `kickside.settings:settings`.
- **Fail-closed runtime context loading:** Transient runtime-context or settings errors return retryable `errors.UNAVAILABLE`. All non-transient errors (including missing or unauthorized components) fail closed with `errors.NOT_FOUND` without revealing whether a connection exists.
- **Tighten-only guardrail precedence:** Workspace `read_only` overrides per-connection `read_write`; workspace and connection UID allowlists are intersected; query range and silence duration caps take the minimum of workspace and connection limits. When `allowed_folder_uids` is configured, `list_alert_rules` filters strictly by verifiable `folderUid` and omits rule groups lacking an allowed `folderUid` (never matching mutable/colliding folder titles).
- **Secret isolation:** `webhook_secret` is never loaded onto regular `GrafanaConnection` objects used for HTTP API calls. `settings_admin_read` (`kickside.settings.api:list_settings.endpoint`) is attached exclusively to zero-egress `verify_webhook_request`, never to any HTTP-capable handler, tool, source, or sink.

## Hardened Outbound HTTPS and SSRF Protection

- **Strict HTTPS:443 origin pinning:** `url_guard.validate_base_url` and `url_guard.validate_url` require `https://` on port 443 with a valid public DNS hostname and pin every outbound URL strictly to the configured `base_url` origin under its `/api/` prefix.
- **Blocked hosts and IP literals:** Rejects all standard and non-canonical IPv4 literals (decimal, hex, octal, shorthand, loopback, RFC1918, CGNAT, link-local), all IPv6 literals (loopback, link-local, ULA, IPv4-mapped, 6to4, Teredo, SIIT, NAT64), `.local`, `.internal`, `.localhost`, trailing-dot FQDNs, and cloud metadata hostnames.
- **Production policy enforcement:** Every HTTP-capable entrypoint attaches `deny_private_http` (denying `http_client.private_ip`, `http_client.insecure_tls`, and `http_client.unix_socket`), `deny_plain_http` (`http://*`), and `deny_metadata_http`. `http_client.private_ip` is never granted.
- **Redirect and response verification:** All HTTP 3xx responses are refused; missing or mismatched `reply.url` origin or path fails closed with `errors.PERMISSION_DENIED`; response bodies are capped at 10 MiB; all 5xx response bodies are completely suppressed; and `glsa_...`, `glc_...`, `Bearer ...`, JWTs, and configured secrets are redacted from error messages.

## Policy and Capability Separation

- **Exact-ID security policies:** Every `security.policy` enumerates exact entry IDs with zero wildcards (`*`) and zero tool shadowing inside `module_access` or `module_runtime`.
- **Pure lifecycle and normalizer handlers:** `get_status`, `delete`, and `normalize_webhook_event` import zero service modules and attach zero secret or HTTP policies.
- **Zero-egress webhook verification:** `verify_webhook_request` imports only `webhook_auth` (no `http_client`, no `service`) and attaches zero HTTP egress policies.
- **Layered tool approval gates:** `grafana_create_annotation`, `grafana_create_silence`, and `grafana_expire_silence` require `approval: { required: true, approve_all: true }`, `[state.read, state.write]` MCP scopes, component `ACCESS.WRITE`, effective `access_mode == "read_write"`, and explicit `confirm == true`.
- **Non-retryable post-2xx mutation failures:** Malformed or empty 2xx mutation responses return `retryable = false` to direct callers so tools never blindly duplicate annotations or silences, while the `at_most_once` sink translates them to `UNCERTAIN` with zero automatic retry.
