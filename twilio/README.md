<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/twilio

Twilio Messaging, Voice, Phone Numbers, and Verify v2 connector for KickSide targeting `https://api.twilio.com/2010-04-01/` and `https://verify.twilio.com/v2/`.

This module installs independently into a [KickSide](https://kickside.ai) host and provides:

- **Typed Service Contract (`kickside.twilio:client`)** — 7 read operations, 4 write operations gated by `ACCESS.WRITE`, `access_mode == "read_write"`, E.164 recipient prefix allowlists (`allowed_recipient_prefixes`), and explicit `confirm: true`, plus secret-isolated `verify_webhook_signature` (constant-time `X-Twilio-Signature` HMAC-SHA1 using the stored Account Auth Token without ever exposing raw secrets).
- **Pullable Automation Sources (`kickside.data:pullable`)** — `twilio_messages` and `twilio_calls` stream messages and call logs incrementally in Twilio's native `DateSent`/`StartTime`-descending order using `wm_ts = max(date_sent|start_time, date_created)` watermarks and immutable `occurred_at = date_created` (omitting server-side `DateSent>` / `StartTime>` filters so `date_sent = null` / `start_time = null` queued records are never excluded), deterministic bounded `seen_at_wm` deduplication (`MAX_SEEN_AT_WM = 200`), pending non-terminal record tracking (`MAX_PENDING = 50`) across polls, fixed-width RFC3339NANO `source_version`, and strict `next_page_uri` account/resource pinning.
- **Writable Automation Sink (`kickside.data:writable`)** — `twilio_sms` delivers outbound SMS messages via the writable `upsert` operation (`result = "created"`) with `at_most_once` delivery semantics, `writable_sink.origin` enforcement, `read_write` gating, and `allowed_recipient_prefixes` compliance.
- **Embedded Documentation** — `wippy.documentation.page` guides for setup, safety model, and messaging workflows.

## Quick start

1. Locate your Twilio **Account SID** (`AC...`) in the Twilio Console and create either a scoped **API Key** (`SK...` + secret, recommended) or retrieve your **Auth Token**.
2. In **Connections → Twilio**, configure:
   - **Account SID** (`account_sid`): Twilio Account SID (`AC` followed by 32 hex characters).
   - **API Key SID / Secret** (`api_key_sid`, `api_key_secret`) or **Auth Token** (`auth_token`): Stored encrypted in private component context; sent strictly via HTTP Basic Auth and never returned to callers.
   - **Default From Number** (`from_number`): Optional E.164 sender number (e.g. `+14155552671`).
   - **Messaging Service SID** (`messaging_service_sid`): Optional `MG...` sender pool SID.
   - **Verify Service SID** (`verify_service_sid`): Optional `VA...` default Verify v2 Service SID.
   - **Access mode** (`access_mode`): `read_only` (default, recommended) or `read_write` (permits approval-gated SMS, Verify, call cancellation, and writable SMS sink deliveries).
   - **Allowed recipient prefixes** (`allowed_recipient_prefixes`): Optional comma-separated E.164 prefix allowlist (e.g. `+1415, +4420`) restricting all outbound SMS and Verify destinations.
   - **Advanced**: `timeout_seconds` (`"5"`–`"120"`, default `"30"`).

## Agent capabilities and MCP presets

- **Twilio Reader (`twilio_reader` / `preset.reader`)**: `twilio_get_account`, `twilio_list_messages`, `twilio_get_message`, `twilio_list_calls`, `twilio_get_call`, `twilio_list_phone_numbers`, `twilio_list_verify_services` (`state.read`, read-only).
- **Twilio Messenger (`twilio_messenger` / `preset.messenger`)**: All 7 read tools plus `twilio_send_sms`, `twilio_start_verification`, and `twilio_check_verification` (`state.read`, `state.write`; `approval.required: true` and `confirm: true`).
- **Twilio Operator (`twilio_operator` / `preset.operator`)**: Full superset of all 7 read tools and all 4 write tools, adding `twilio_cancel_call` (`approval.required: true` and `confirm: true`).

## Security guarantees

- **Strict HTTPS:443 origin & path pinning:** Outbound HTTP functions enforce `provider_http_egress_policy` (`^https://(api\.twilio\.com(:443)?/2010-04-01/|verify\.twilio\.com(:443)?/v2/)`), `deny_private_http`, `deny_plain_http`, and `deny_metadata_http`. `url_guard` blocks plain HTTP, private/metadata hosts, octal/shorthand/hex IPv4, malformed/private RFC 4291 IPv6, trailing-dot domains, redirects, and path traversal.
- **Secret, Basic Auth, OTP & 5xx redaction:** Auth Tokens, API Key Secrets, Basic base64 credentials, Verify OTP codes, and raw upstream 5xx bodies are redacted before returning errors.
- **Least-privilege exact-ID policies:** `module_access`, `module_runtime`, `reader_tools`, `messenger_tools`, and `operator_tools` enumerate every entry ID explicitly with zero `*` wildcards and zero tool shadowing.
- **Recipient allowlists and human approval:** All outbound SMS, Verify, and call mutations require `ACCESS.WRITE`, `access_mode == "read_write"`, human approval, `confirm: true`, strict E.164/SID validation, and `allowed_recipient_prefixes` compliance.

## Development

```sh
make -C twilio lockrefresh
make -C twilio lint test
make -C twilio test-pg
```

See [src/README.md](src/README.md) for registry namespaces, contracts, automation ports, and security policies.
