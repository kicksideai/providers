<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Datadog Safety Model, Tag Allowlists, and Guardrails

The `kickside/datadog` connector applies defense-in-depth across network egress, credential isolation, tag scoping, write approvals, and 64-bit numeric ID integrity.

## Read-Only Default and Layered Write Gates

Every Datadog connection defaults to `access_mode: read_only`. Mutating Datadog requires four independent gates to pass simultaneously:

1. **Component ACL:** The caller must hold `ACCESS.WRITE` on the target Datadog connection component.
2. **Connection Mode:** The connection must be explicitly configured with `access_mode: read_write`.
3. **Human Approval:** Every write tool (`DatadogMuteMonitor`, `DatadogUnmuteMonitor`, `DatadogCreateDowntime`, `DatadogCancelDowntime`, `DatadogCreateEvent`) declares `approval: { required: true, approve_all: true }` and requires both `state.read` and `state.write` MCP scopes.
4. **Explicit Confirmation:** High-impact alert suppression and downtime mutations (`DatadogMuteMonitor`, `DatadogCreateDowntime`, `DatadogCancelDowntime`) additionally require `confirm: true`.

## Tag Allowlist Enforcement (`allowed_tags`)

Configure `allowed_tags` (for example `env:prod,team:payments`) to restrict a connection to specific Datadog tag scopes. Non-string values fail closed immediately when loading the connection.

- **Monitors (`list_monitors`, `get_monitor`, `mute_monitor`, `unmute_monitor`, `datadog_monitors`):** Only monitors carrying at least one allowed tag are returned or mutated. Pre-flight `get_monitor` verification runs before muting or unmuting, and explicit mute/unmute scopes must stay strictly within `allowed_tags` without wildcards (`*`) or `OR`/`NOT` broadening.
- **Downtimes (`list_downtimes`, `create_downtime`, `cancel_downtime`):** Downtime scopes must be bounded by `allowed_tags`. Before canceling a downtime, the connector fetches `GET /api/v2/downtime/{id}` and verifies the downtime's scope matches `allowed_tags`.
- **Logs (`search_logs`):** Caller queries are automatically wrapped as `(<allowed_tag_1> OR <allowed_tag_2>) AND (<query>)` so Datadog enforces the tag boundary server-side.
- **Metrics (`query_metrics`):** Every `{...}` scope selector in the metric query expression must include an allowed tag and must not use wildcard or `OR` broadening.
- **Events and SLOs (`list_events`, `create_event`, `list_slos`):** Returned rows are filtered by `allowed_tags`, and `create_event` requires at least one allowed tag on the new event.

## Network Egress, SSRF, and Redaction Guarantees

- **Strict Egress Pinning:** Every outbound HTTP entry attaches `provider_http_egress_policy` (pinning `https://api.<site>/api/v[12]/` on port 443 for the 6 official Datadog sites), `deny_private_http`, `deny_plain_http`, and `deny_metadata_http`.
- **No Unverified Redirects:** HTTP 3xx responses and missing or cross-origin `reply.url` values are rejected with `PERMISSION_DENIED`.
- **Credential and 5xx Redaction:** `DD-API-KEY`, `DD-APPLICATION-KEY`, `api_key`, `app_key`, and upstream 5xx bodies are redacted before returning errors.
- **Exact 64-Bit ID Preservation:** Monitor and event IDs are validated via `math.tointeger` and serialized as exact unquoted JSON integer literals (`api.int64`), preventing float64 rounding corruption on large Datadog IDs.
