<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/pipedrive

Connect your Pipedrive CRM account to KickSide for sales pipeline inspection, deal and contact management, approval-gated CRM mutations, Webhooks v2 verification and normalization, and automated CRM data synchronization.

## What this module provides

- **OAuth 2.0 Provider (`kickside.pipedrive.oauth:provider`):** Standard Pipedrive OAuth 2.0 authorization (`https://oauth.pipedrive.com/oauth/authorize` and `https://oauth.pipedrive.com/oauth/token`) using HTTP Basic client credentials (`client_secret_basic`), form-encoded token requests, `api_domain` capture, and granular Pipedrive scopes (`base`, `deals:read`, `deals:full`, `contacts:read`, `contacts:full`, `activities:read`, `activities:full`, `users:read`, `search:read`), plus admin-validated workspace settings (`access_mode`, `allowed_pipeline_ids`, `max_deal_value`, `timeout_seconds`, `webhook_secret`).
- **API Token Connection (`kickside.pipedrive.connection:connection`):** Direct connection binding storing `api_token` and optional `webhook_secret` in encrypted private component context (`read_access: admin`) and authenticating exclusively via the `x-api-token` header.
- **Typed Client Contract (`kickside.pipedrive:client`):** Exposes 10 read methods (`list_pipelines`, `list_stages`, `list_deals`, `get_deal`, `list_persons`, `get_person`, `list_organizations`, `list_activities`, `search_items`, `list_users`), 5 write methods (`create_deal`, `update_deal`, `create_person`, `create_activity`, `add_note`), zero-egress `verify_webhook_request`, and pure `normalize_webhook_payload`.
- **Agent Capabilities & MCP Presets (`kickside.pipedrive.traits`):**
  - `pipedrive_reader` / `preset.reader` — 10 read-only CRM inspection and search tools (`state.read`).
  - `pipedrive_writer` / `preset.writer` — 10 read tools plus approval-gated contact, activity, and note creation (`PipedriveCreatePerson`, `PipedriveCreateActivity`, `PipedriveAddNote`).
  - `pipedrive_operator` / `preset.operator` — full read access plus all 5 approval-gated write tools including `PipedriveCreateDeal` and `PipedriveUpdateDeal`.
- **Automation Sources & Writable Sink (`kickside.pipedrive.source`, `kickside.pipedrive.sink`):** Pullable `pipedrive_deals`, `pipedrive_persons`, and `pipedrive_organizations` sources (`kickside.data:pullable` with `reconcile.pull_keys`), plus the `pipedrive_deal` writable sink (`kickside.data:writable`, `delivery: at_most_once`).
- **Embedded Documentation (`kickside.pipedrive.docs`):** Guides under `connectors/pipedrive/` covering OAuth and API token setup, safety guardrails, CRM syncs, deal sink semantics, and Webhooks v2 verification.

## Security guarantees

- **Tighten-only admin policy trust boundary:** `access_mode`, `allowed_pipeline_ids`, `max_deal_value`, `timeout_seconds`, `company_domain`, and `webhook_secret` are read exclusively from encrypted `private_context` and admin-managed `kickside.settings:settings` (never from user-writable `public_meta`). Workspace `read_only` always wins, `allowed_pipeline_ids` intersects and fails closed on empty intersection, and `max_deal_value` takes the stricter minimum.
- **Pinned HTTPS:443 egress:** Outbound HTTP requests are pinned strictly to `https://([a-z0-9-]+\.)?pipedrive.com/api/v[12]/` via `url_guard` and `provider_http_egress_policy`, with RFC 3986 authority parsing, private/loopback/CGNAT/IMDS/IPv6 blocking, fail-closed `reply.url` parity, 3xx refusal, 10 MiB body cap, 5xx body suppression, and canonical `kickside.contract:credential_redaction`.
- **Exact-ID least-privilege policies:** `module_access`, `module_runtime`, `reader_tools`, `writer_tools`, and `operator_tools` enumerate exact entry IDs with zero `*` wildcards and zero tool shadowing. `settings_admin_read` is attached exclusively to zero-egress `verify_webhook_request`.
