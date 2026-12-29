<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# kickside/zoom

First-class Zoom REST API v2 connector for KickSide covering **Meetings**, **Cloud Recordings & Transcript metadata**, **Users**, **Webinars**, and **secret-isolated Webhook verification**.

## Features

- **Canonical OAuth 2.0 (`kickside.zoom.oauth:provider`)** via `kickside/oauth` with PKCE `S256`, `client_secret_basic`, form-encoded token exchange, persisted token rotation, single-retry 401 refresh (`rejected_access_token`), and modern Zoom granular scopes (zero deprecated classic scopes).
- **Manual Access-Token / Server-to-Server-Token Connection (`kickside.zoom.connection:connection`)** stored exclusively in admin-protected `private_context` with encrypted `secret_fields` (`access_token`, `webhook_secret_token`).
- **Strict Trust Boundary & Transport Hardening:**
  - Never reads guardrails, provider identity, or connection state from user-writable `public_meta`.
  - OAuth connections verify `opened:get_info({})` (`provider == "zoom"`, rejecting `needs_reauth` / `disabled`) and propagate transient DB/Raft errors without masking.
  - Strict `https://api.zoom.us(:443)?/v2/` egress pinning, RFC 3986 authority parsing, non-canonical IPv4/IPv6/metadata blocking, fail-closed `reply.url` origin and path parity, 3xx refusal, 10 MiB body cap, complete 5xx body suppression, and `capacity_http.wrap` rate-limit coordination (`Retry-After`, `X-RateLimit-Retry-After`, `X-RateLimit-Reset`).
- **Secret-Isolated Webhook Verification:**
  - `verify_webhook_signature` (HMAC-SHA256 `v0:<timestamp>:<body>` with replay window check and `crypto.constant_time_compare`) and `create_url_validation_response` (`endpoint.url_validation` `encryptedToken`) attach `settings_admin_read` ONLY to these two zero-egress handlers — never to tools, sources, sink, or HTTP handlers.
  - `normalize_webhook_payload` is a pure metadata-only normalizer with zero policies and zero `service` import.
- **Curated Agent & MCP Capabilities (`kickside.zoom.traits`):**
  - 8 read-only tools (`state.read`), 4 approval-gated write tools (`state.read` + `state.write`, `confirm: true`, `access_mode = read_write`, `allowed_host_domains` enforcement).
  - 3 traits (`zoom_reader`, `zoom_scheduler`, `zoom_operator`), 3 MCP presets (`preset.reader`, `preset.scheduler`, `preset.operator`), and split exact-ID `tool_access` policies with zero wildcards.
- **Pullable Sources & Writable Sink:**
  - 3 `kickside.data:pullable` sources (`zoom_meetings`, `zoom_recordings` with automatic 30-day multi-window chunking, `zoom_users`) with `reconcile.pull_keys`.
  - 1 `kickside.data:writable` sink (`zoom_meeting`, `delivery: at_most_once`, `operations: { upsert: {} }`).

## Development & Verification

```bash
make -C zoom lockrefresh
make -C zoom lint
make -C zoom test
make -C zoom test-pg
```
