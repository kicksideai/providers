<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/calendly

Production-ready KickSide connector for **Calendly REST API v2** covering scheduling, event types, scheduled events, invitees, real-time availability, lead qualification, and webhook verification.

## Features

- **Dual Authentication (OAuth 2.0 PKCE + Personal Access Token):**
  - Canonical `kickside/oauth` OAuth 2.0 provider (`kickside.calendly.oauth:provider`) using `https://auth.calendly.com/oauth/authorize` and `https://auth.calendly.com/oauth/token` with `client_secret_basic`, form-encoded token exchange, PKCE `S256`, persisted refresh-token rotation, and authoritative `opened:get_info({})` provider/state verification.
  - Manual Personal Access Token connection (`kickside.calendly.connection:connection`) with encrypted `access_token` and optional `webhook_signing_key` stored strictly in admin-protected `private_context`.
- **Hardened Transport & SSRF Defense:**
  - Strict HTTPS:443 pinning to `https://api.calendly.com` with RFC 3986 authority parsing, non-canonical IPv4/IPv6/IMDS blocking, strict Calendly resource URI validation (`organization`, `user`, `event_type`, `scheduled_event`, `invitee`), fail-closed `reply.url` same-origin + path parity, 3xx refusal, 10 MiB response cap, complete 5xx body suppression, fail-closed malformed 2xx JSON handling, `capacity_http.wrap` honoring `Retry-After` and `X-RateLimit-Reset`, single 401 OAuth refresh retry, and prose-safe secret redaction.
- **Secret-Isolated Webhook Verification & Normalization:**
  - `verify_webhook_signature` verifies `Calendly-Webhook-Signature` (`t=<unix>,v1=<hmac_sha256_hex>`) with replay-window enforcement and `crypto.constant_time_compare`, zero HTTP egress policies, and `settings_admin_read` attached exclusively to this zero-egress handler.
  - `normalize_webhook_payload` is a pure metadata-only normalizer with zero policies and zero service imports.
- **Curated Agent Tools, Traits & MCP Presets:**
  - 8 read tools (`calendly_get_current_user`, `calendly_list_event_types`, `calendly_get_event_type`, `calendly_list_scheduled_events`, `calendly_get_scheduled_event`, `calendly_list_event_invitees`, `calendly_list_available_times`, `calendly_list_organization_memberships`).
  - 3 approval-gated write tools (`calendly_create_scheduling_link`, `calendly_cancel_event`, `calendly_mark_invitee_no_show`) enforcing `ACCESS.WRITE`, `access_mode = read_write`, caller-side pre-flight `allowed_invitee_domains` checks (Calendly single-use booking URLs are bearer links not email-bound by Calendly), and `confirm = true`.
  - 3 traits (`calendly_reader`, `calendly_scheduler`, `calendly_operator`) and 3 matching MCP presets (`preset.reader`, `preset.scheduler`, `preset.operator`) backed by split exact-ID `tool_access` policies.
- **Pullable Sources & Writable Sink:**
  - 3 `kickside.data:pullable` sources with `reconcile.pull_keys`: `calendly_scheduled_events`, `calendly_event_types`, and `calendly_invitees`.
  - 1 `kickside.data:writable` `at_most_once` sink: `calendly_scheduling_link` (`operations: { upsert: {} }`) with `dest_ref` parity `noop` and contract-valid `provider_unavailable` routing to `UNCERTAIN` when `booking_url` is absent after a 2xx POST.

## Local Verification

```bash
cd calendly
make lockrefresh
make verify
make test-pg
```
