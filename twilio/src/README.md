<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/twilio

Connect Twilio accounts to KickSide via Programmable Messaging, Voice, Incoming Phone Numbers (`/2010-04-01/`), and Verify v2 (`/v2/`) on `https://api.twilio.com` and `https://verify.twilio.com`.

## What this module provides

- **Connection (`kickside.twilio.connection:connection`)** — Credential-backed Messaging connection supporting Account SID + Auth Token or API Key SID + Secret, encrypted secret fields, default E.164 sender / Messaging Service / Verify Service SIDs, `read_only` default mode, `allowed_recipient_prefixes` E.164 allowlist, `test_connection` (`GET /2010-04-01/Accounts/{AccountSid}.json`), and paginated `discover_resources` over Incoming Phone Numbers and Verify Services.
- **Typed Client Contract (`kickside.twilio:client`)** — 7 read operations (`get_account`, `list_messages`, `get_message`, `list_calls`, `get_call`, `list_phone_numbers`, `list_verify_services`), 4 write operations (`send_sms`, `start_verification`, `check_verification`, `cancel_call`), and secret-isolated constant-time `verify_webhook_signature` (`X-Twilio-Signature` HMAC-SHA1).
- **Agent Traits & MCP Presets (`kickside.twilio.traits`)** — `twilio_reader`, `twilio_messenger`, and `twilio_operator` traits plus `preset.reader`, `preset.messenger`, and `preset.operator` MCP presets, with `approval.required: true` and `confirm: true` on every mutating tool.
- **Pullable Automation Sources (`kickside.twilio.source`)** — `twilio_messages` and `twilio_calls` implementing `kickside.data:pullable` via `DateSent`/`StartTime`-descending scanning with `wm_ts = max(date_sent|start_time, date_created)` watermarks, immutable `occurred_at = date_created`, and safe trailing-row boundary stop (omitting server-side `DateSent>` / `StartTime>` filters so queued records with `date_sent = null` / `start_time = null` are never excluded), deterministic `seen_at_wm` deduplication (`MAX_SEEN_AT_WM = 200`), bounded pending non-terminal record tracking (`MAX_PENDING = 50`), fixed-width RFC3339NANO `source_version`, and account/resource-pinned `next_page_uri` pagination.
- **Writable SMS Sink (`kickside.twilio.sink`)** — `twilio_sms` implementing `kickside.data:writable` (`at_most_once`, `record`, `upsert` returning `result = "created"`) with `writable_sink.origin`, `read_write` mode, and `allowed_recipient_prefixes` enforcement.
- **Documentation (`kickside.twilio.docs`)** — Embedded `wippy.documentation.page` guides for setup, safety model, and messaging workflows.

## Registry namespaces

- `kickside.twilio` — `ns.definition`, dependencies, `endpoint_api` / `endpoint_verify` requirements, and `kickside.twilio:client` contract.
- `kickside.twilio.client` — `url_guard`, `webhook_verify`, `api`, and `service`.
- `kickside.twilio.connection` — `connection` contract binding, pure `lifecycle` (`get_status`, `delete`), and typed client handlers.
- `kickside.twilio.traits` — 11 tools, 3 agent traits, and 3 MCP presets.
- `kickside.twilio.source` — `twilio_messages` and `twilio_calls` pullable sources and automation ports.
- `kickside.twilio.sink` — `twilio_sms` writable SMS sink and automation port.
- `kickside.twilio.docs` — Embedded operational guides.
- `kickside.twilio.security` — Exact-ID `module_access`, `module_runtime`, split `reader_tools` / `messenger_tools` / `operator_tools` (`intent: tool_access`), `provider_http_egress_policy`, `secret_context_dispatch`, `secret_context_read`, `deny_private_http`, `deny_plain_http`, and `deny_metadata_http`.
