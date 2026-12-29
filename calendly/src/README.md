<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# KickSide Calendly Connector

Connect Calendly REST API v2 to KickSide for scheduling inspection, event type discovery, invitee tracking, availability lookups, single-use booking links, webhook verification, and automated data syncs.

## Authentication Modes

- **Calendly OAuth 2.0 (recommended):** Configure `client_id` and `client_secret` in Workspace Settings under **Integrations -> Calendly** (or `CALENDLY_CLIENT_ID` / `CALENDLY_CLIENT_SECRET`), then connect via OAuth 2.0 with PKCE (`S256`) and automatic token refresh.
- **Calendly Personal Access Token:** Create a connection using a Calendly Personal Access Token stored encrypted in private context, along with optional organization URI, access mode, invitee domain allowlist, webhook signing key, and request timeout.

## Safety Defaults

- Every new connection defaults to `access_mode = read_only`.
- Mutating tools (`calendly_create_scheduling_link`, `calendly_cancel_event`, `calendly_mark_invitee_no_show`) require human approval, component `WRITE` access, `access_mode = read_write`, and `confirm = true`.
- Optional `allowed_invitee_domains` performs a caller-side pre-flight lead-qualification check before minting single-use scheduling links (Calendly single-use booking URLs are bearer links not email-bound by Calendly).
- Outbound HTTP requests are pinned strictly to `https://api.calendly.com` on port 443 with strict Calendly resource URI validation.

## Capabilities & Sync Ports

- **Agent Traits & MCP Presets:** `calendly_reader` (read-only), `calendly_scheduler` (reads + single-use booking link creation), and `calendly_operator` (full scheduling read/write including cancellations and no-show marking).
- **Pullable Data Sources:** `calendly_scheduled_events`, `calendly_event_types`, and `calendly_invitees` with incremental watermarks and key reconciliation.
- **Writable Data Sink:** `calendly_scheduling_link` (`at_most_once`) for automated lead-qualification single-use booking links.
- **Webhooks:** `verify_webhook_signature` validates `Calendly-Webhook-Signature` HMAC-SHA256 headers with replay tolerance, and `normalize_webhook_payload` produces redacted metadata envelopes.
