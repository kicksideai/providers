<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# PagerDuty Safety Model, Service Allowlists, and Webhooks v3 HMAC

`kickside/pagerduty` is designed around defense-in-depth so operational agents can investigate production outages safely without risking unapproved pages, silent incident closures, or cross-service mutations.

## Read-Only Default and Layered Write Controls

Every PagerDuty write operation (`pagerduty_trigger_incident`, `pagerduty_acknowledge_incident`, `pagerduty_resolve_incident`, `pagerduty_reassign_incident`, `pagerduty_add_incident_note`, and `pagerduty_create_maintenance_window`) must pass five independent gates:

- **Policy & Scope Separation:** Read tools require `state.read` (`reader_tools`). Responder actions require `responder_tools` (`state.read` + `state.write`). Full lifecycle and maintenance actions require `operator_tools`. Neither `module_access` nor `module_runtime` grants tool execution.
- **Component WRITE ACL:** Every mutation loads credentials with `component.ACCESS.WRITE`, rejecting callers with read-only connection access.
- **Connection Access Mode:** Connections default to `read_only`; server-side code refuses every write unless `access_mode == "read_write"`.
- **Human Approval and Explicit Confirmation:** Every write tool declares `approval: { required: true, approve_all: true }`. High-impact actions (`resolve`, `reassign`, and `create_maintenance_window`) additionally require `confirm: true` in both the tool layer and the underlying service.
- **Validated `From:` Attribution:** Every write requires a validated PagerDuty user email in the `From:` header so PagerDuty's audit trail attributes every action cleanly.

## Service Allowlist Enforcement

When `allowed_service_ids` is configured on a connection:

- `pagerduty_list_incidents` automatically scopes queries to the allowlist and rejects any explicit `service_ids` outside it with `PERMISSION_DENIED`.
- `pagerduty_get_incident`, `pagerduty_list_incident_notes`, `pagerduty_acknowledge_incident`, `pagerduty_resolve_incident`, `pagerduty_reassign_incident`, and `pagerduty_add_incident_note` verify that the target incident belongs to an allowed service before returning notes or mutating state.
- `pagerduty_trigger_incident` and `pagerduty_create_maintenance_window` verify every target service ID before sending any request to PagerDuty.

## Network Egress Pinning and Redaction

Outbound HTTP functions attach `provider_http_egress_policy` pinning HTTPS requests strictly to `https://api.pagerduty.com(:443)?/` or `https://api.eu.pagerduty.com(:443)?/`, paired with `deny_private_http`, `deny_plain_http`, and `deny_metadata_http`. HTTP redirects and cross-origin responses are refused, and API tokens, webhook secrets, and raw 5xx upstream response bodies are redacted before returning errors.

## Webhooks v3 Signature Verification

PagerDuty Webhooks v3 signs deliveries with HMAC-SHA256 in the `X-PagerDuty-Signature` header using comma-separated versioned entries (`v1=<64-hex>,v1=<64-hex>`) to support secret rotation. Call `kickside.pagerduty:client.verify_webhook_signature` with `{ raw_body, signature_header }`: it evaluates every `v1` digest using constant-time bytewise comparison without making outbound HTTP calls or exposing the secret.
