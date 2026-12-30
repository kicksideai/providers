<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Twilio Setup and Account Credentials

This guide explains how to configure a `kickside/twilio` connection in KickSide using either a scoped Twilio API Key (recommended) or an Account Auth Token.

## Prerequisites

- A Twilio account with an **Account SID** matching `AC` followed by 32 hexadecimal characters.
- Either:
  - A **Twilio API Key SID** (`SK...`) and **API Key Secret** created in **Account → API keys & tokens** (recommended because keys can be rotated and revoked independently of your master Auth Token; a Standard key cannot read the account resource, so `twilio_get_account` needs a Main key or the Auth Token), or
  - Your Twilio **Auth Token** from the Twilio Console dashboard.
- Optional defaults if you plan to send SMS or run Verify v2 flows:
  - An active E.164 Twilio sender phone number (for example `+14155552671`) or a **Messaging Service SID** (`MG...`).
  - A **Verify v2 Service SID** (`VA...`) created under **Verify → Services**.

## Connection fields

Configure the following fields when creating a connection in **Connections → Twilio**:

- **Account SID (`account_sid`, required):** Your Twilio `AC...` account identifier. Every Programmable Messaging, Voice, and Incoming Phone Number request is pinned strictly to `/2010-04-01/Accounts/<account_sid>/`.
- **Auth Token (`auth_token`, optional secret):** Stored encrypted in private component context. Leave empty when using an API Key SID and Secret.
- **API Key SID (`api_key_sid`, optional):** Scoped `SK...` key identifier used as the HTTP Basic Auth username.
- **API Key Secret (`api_key_secret`, optional secret):** Stored encrypted in private component context and paired with `api_key_sid`.
- **Default From phone number (`from_number`, optional):** Default E.164 sender number (`+[1-9]...`) used by `twilio_send_sms` and the `twilio_sms` sink when the request does not specify `from` or `messaging_service_sid`.
- **Default Messaging Service SID (`messaging_service_sid`, optional):** Default `MG...` sender pool used when `from_number` is unset.
- **Default Verify Service SID (`verify_service_sid`, optional):** Default `VA...` Verify v2 service used by `twilio_start_verification` and `twilio_check_verification`.
- **Access mode (`access_mode`, default `read_only`):** Keep `read_only` for log inspection, dashboards, and pullable message/call syncs. Switch to `read_write` only when outbound SMS, Verify mutations, call cancellations, or the writable SMS sink are required.
- **Allowed recipient E.164 prefixes (`allowed_recipient_prefixes`, optional):** Comma-separated list of E.164 prefixes (for example `+1415, +4420, +15551234567`) restricting every outbound SMS and Verify destination.
- **Request timeout (`timeout_seconds`, advanced, default `"30"`):** String-typed integer between `"5"` and `"120"` bounding each outbound HTTP request (further narrowed by caller deadlines).

## Verifying connectivity and discovering resources

1. Save the connection to trigger `test_connection`, which calls `GET /2010-04-01/Accounts/{AccountSid}.json`, confirms the returned Account SID matches your configured `account_sid`, and rejects closed accounts.
2. Run resource discovery (`discover_resources`) to list available Incoming Phone Numbers (`twilio_phone_number`) and Verify v2 Services (`twilio_verify_service`). Both resource types are selectable in connection pickers and support pagination and query filtering.
