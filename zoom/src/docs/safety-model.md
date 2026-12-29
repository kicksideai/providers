<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# Zoom Safety Model, Domain Allowlists, and Secret Isolation

`kickside/zoom` is built around strict least privilege, fail-closed validation, and complete isolation between secret verification and outbound HTTP access.

## Trust Boundaries

- **Zero `public_meta` trust:** Guardrails (`access_mode`, `allowed_host_domains`, `default_user_id`, `timeout_seconds`), provider identity, and connection state are NEVER read from user-writable `public_meta`.
- **Manual connection fail-closed:** Manual connections read exclusively from admin-protected `private_context`. A corrupted or whitespace-only `access_token` fails immediately with `INVALID` and never falls through to OAuth.
- **Authoritative OAuth verification:** OAuth connections open `kickside.oauth:oauth_connection_contract` and call `opened:get_info({})` to verify `provider == "zoom"` and reject `needs_reauth` or `disabled` states. Transient database or Raft errors (`UNAVAILABLE`, `TIMEOUT`, `INTERNAL`) propagate cleanly without masking.

## Outbound Transport & SSRF Hardening

- **Pinned egress:** `provider_http_egress_policy` restricts outbound HTTPS exclusively to `^https://api\.zoom\.us(:443)?/v2/`. Plain HTTP, private IPs, insecure TLS, Unix sockets, and cloud metadata endpoints are explicitly denied.
- **Strict URL validation:** `url_guard` uses an RFC 3986 authority split (`^([^/%?#]+)(.*)$`), enforces HTTPS port 443, rejects non-canonical IPv4/IPv6/metadata hosts, trailing dots, userinfo, fragments, and path traversal.
- **Fail-closed response checks:** Missing, empty, or whitespace `reply.url` values are refused. Both final origin AND final path must match the requested URL; 3xx redirects are never followed.
- **Response integrity & redaction:** Responses are capped at 10 MiB, malformed 2xx JSON fails closed (with explicit `204 No Content` support only for `PATCH`/`DELETE`), upstream 5xx bodies are completely suppressed, and tokens/JWTs are redacted without corrupting normal prose.
- **Rate-limit coordination:** All outbound calls execute through `capacity_http.wrap`, honoring `Retry-After`, `X-RateLimit-Retry-After`, and `X-RateLimit-Reset`.

## Secret-Isolated Webhook Verification

`settings_admin_read` (`access` on `kickside.settings.api:list_settings.endpoint`) and `settings_secret_get` (`contract.call` on `get`) are split into separate non-overlapping policies and attached ONLY to `verify_webhook_signature` and `create_url_validation_response`, which carry ZERO HTTP egress policies. Tools, pullable sources, the writable sink, and live HTTP handlers attach only non-secret `settings_read` (which never grants access to `kickside.settings.api:list_settings.endpoint`).

## Capability Tiers & Write Guardrails

- `zoom_reader` (`reader_tools`): 8 read-only tools (`state.read`).
- `zoom_scheduler` (`scheduler_tools`): read tools plus approval-gated create, update, and add-registrant tools (`state.read` + `state.write`, excluding deletion).
- `zoom_operator` (`operator_tools`): full scheduling access plus approval-gated meeting deletion.

Every mutating operation requires human approval, component `ACCESS.WRITE`, `access_mode = read_write`, `confirm = true`, and compliance with `allowed_host_domains` (enforced on host emails, `alternative_hosts`, target meeting hosts, and registrant emails).
