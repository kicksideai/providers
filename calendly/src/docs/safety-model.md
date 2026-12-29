<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Calendly Safety Model, URI Guards, and Invitee Domain Controls

`kickside/calendly` is built around strict least-privilege isolation, fail-closed validation, and explicit human approval on every mutating scheduling action.

## Trust Boundary and Secret Isolation

- **No policy reads from user-writable `public_meta`:** Connection settings (`access_mode`, `default_organization_uri`, `allowed_invitee_domains`, `timeout_seconds`) are read strictly from admin-protected `private_context` and validated workspace settings (`kickside.calendly.oauth`).
- **Strict OAuth verification:** OAuth connections always call `opened:get_info({})` to verify `info.provider == "calendly"` and reject `needs_reauth` or `disabled` states. Transient database or transport failures propagate cleanly as retryable errors instead of silently degrading.
- **No silent fallback on manual tokens:** A manual Personal Access Token connection with a corrupted or whitespace-only `access_token` fails closed (`errors.INVALID`) and never falls through to OAuth.
- **Secret-only admin settings:** `read_access: admin` is applied strictly to secret settings (`client_id`, `client_secret`, `webhook_signing_key`). Non-secret policy settings remain readable to runtime functions via `settings_read` (`get_namespace`) without granting `list_settings.endpoint` access.
- **Exclusive webhook key isolation:** `settings_admin_read` is attached ONLY to the zero-egress `verify_webhook_signature` handler and is never attached to tools, sources, sink, or outbound HTTP functions.

## Transport Pinning and SSRF Defense

- **Strict origin and port pinning:** Outbound HTTP policy (`provider_http_egress_policy`) and `url_guard` allow HTTPS port 443 requests exclusively to `https://api.calendly.com/` paired with `deny_private_http`, `deny_plain_http`, and `deny_metadata_http` (including IPv4/IPv6 IMDS and Alibaba metadata addresses).
- **Strict Calendly resource URI validation:** Every `organization`, `user`, `event_type`, `scheduled_event`, and `invitee` parameter is validated against `https://api.calendly.com/<resource>/<uuid>` with RFC 3986 authority parsing and path-traversal rejection.
- **Fail-closed redirect and response checks:** Missing or whitespace `reply.url` values, cross-origin redirects, path-changing same-origin redirects, and 3xx responses are refused immediately. Responses are capped at 10 MiB, 5xx bodies are completely suppressed, and malformed 2xx JSON fails closed.
- **Rate-limit capacity protection:** Transport calls execute inside `capacity_http.wrap`, honoring both `Retry-After` and `X-RateLimit-Reset` headers and using a single 401 OAuth token refresh retry via `rejected_access_token`.

## Capability Tiers and Mutation Guardrails

- **Calendly Reader (`calendly_reader` / `reader_tools`):** 8 strictly read-only inspection tools (`state.read`).
- **Calendly Scheduler (`calendly_scheduler` / `scheduler_tools`):** Read tools plus approval-gated `calendly_create_scheduling_link` for lead qualification. Cannot cancel events or mark no-shows.
- **Calendly Operator (`calendly_operator` / `operator_tools`):** Full read access plus `calendly_create_scheduling_link`, `calendly_cancel_event`, and `calendly_mark_invitee_no_show`.
- **Mandatory mutation checks:** All 3 write tools require `approval: { required: true, approve_all: true }`, component `ACCESS.WRITE`, `access_mode = read_write`, and `confirm = true`.
- **Invitee domain allowlist (caller-side pre-flight check):** When `allowed_invitee_domains` is configured, `calendly_create_scheduling_link` and the `calendly_scheduling_link` sink require `invitee_email` and reject domains outside the allowlist before calling Calendly. Note that Calendly single-use scheduling links are bearer booking URLs that are not email-bound by Calendly, so `allowed_invitee_domains` is a caller-side pre-flight lead-qualification check only and is not enforced by Calendly on the resulting booking URL.
