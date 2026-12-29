<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# WhatsApp Safety Model, Recipient Allowlists, and Write Guardrails

`kickside/whatsapp` enforces defense-in-depth across network egress, credentials, recipient targeting, human approval, and component ACL boundaries.

## Read-Only by Default and Component ACL Isolation

- New connections default to `access_mode = read_only`. Every write operation (`send_text`, `send_template`, `send_media`, `mark_read`, and the writable message sink) is refused server-side with `PERMISSION_DENIED` unless `access_mode == "read_write"`.
- Read operations require component `ACCESS.READ`; write operations require component `ACCESS.WRITE`. Unknown or unauthorized connections are hidden consistently as `NOT_FOUND` with zero secret disclosure.
- `get_status` and `delete` delegate directly to `base_connection` with zero HTTP client imports, zero secret reads, and zero egress policies.

## E.164 Validation and Recipient Prefix Allowlists

- Every outbound recipient (`to`) is normalized and validated strictly as an ITU-T E.164 number (7 to 15 digits, no leading zero, optional leading `+`).
- When `allowed_recipient_prefixes` is configured on a connection, every outbound text, template, media, and writable sink send is verified against the prefix allowlist before any HTTP call is issued. Non-matching recipients fail closed with `PERMISSION_DENIED`.

## Human Approval and Explicit Confirmation

- Every mutating agent/MCP tool (`whatsapp_send_text`, `whatsapp_send_template`, `whatsapp_send_media`, `whatsapp_mark_read`) declares `approval: { required: true, approve_all: true }`, requires `state.read` and `state.write` MCP scopes, and unconditionally enforces `confirm: true`.
- Tool access policies are split cleanly with exact resource IDs and zero `*` wildcards:
  - `reader_tools` grants only the 5 read tools (`whatsapp_reader` and `preset.reader`).
  - `messenger_tools` adds text sends, template sends, and read receipts (`whatsapp_messenger` and `preset.messenger`).
  - `operator_tools` adds media sends (`whatsapp_operator` and `preset.operator`).
- `module_access` and `module_runtime` never shadow tool, trait, or preset entries, and never include `deny_*_http` policies.

## SSRF Protection, Media Safety, and Secret Redaction

- Outbound HTTP functions attach all 6 service-only security policies (`secret_context_dispatch`, `secret_context_read`, `provider_http_egress_policy`, `deny_private_http`, `deny_plain_http`, `deny_metadata_http`).
- `provider_http_egress_policy` pins outbound traffic strictly to `^https://graph\.facebook\.com(:443)?/v[0-9]+\.[0-9]+/`.
- `url_guard` rejects plain HTTP, non-443 ports, redirects (3xx or cross-origin `response.url`), userinfo, fragments, path traversal, trailing-dot domains, private IPv4/IPv6 ranges, cloud metadata hosts (including `169.254.169.254`, `100.100.100.200`, `fd00:ec2::254`, and IPv4-mapped/NAT64 encodings), and non-canonical numeric IPv4 (octal, hex, shorthand, integer).
- `whatsapp_get_media_metadata` returns only sanitized metadata (`id`, `messaging_product`, `mime_type`, `sha256`, `file_size`) and never exposes temporary download URLs or access tokens.
- `whatsapp_send_media` and template media parameters validate external `link` values as public HTTPS URLs via `url_guard.validate_public_media_url`.
- Error messages redact `access_token`, `app_secret`, `webhook_verify_token`, `Authorization: Bearer` headers, Meta `EAA...` tokens, and completely suppress upstream 5xx response bodies.
