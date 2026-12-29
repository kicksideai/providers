<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/pipedrive

Pipedrive SMB Sales CRM connector for KickSide built on Pipedrive REST API v2 (with v1 for notes and users), supporting OAuth 2.0 and personal API token (`x-api-token`) connections, tighten-only workspace admin guardrails (`access_mode`, `allowed_pipeline_ids`, `max_deal_value`, `timeout_seconds`), 15 curated agent/MCP tools, zero-egress constant-time webhook verification & v2 payload normalization, 3 pullable CRM sources, and a writable deal sink.

## Features

- **OAuth 2.0 & API Token Connections:** Supports both `kickside.pipedrive.oauth:provider` (`oauth.pipedrive.com`, HTTP Basic client authentication, granular scopes, `api_domain` capture) and `kickside.pipedrive.connection:connection` (personal API token sent exclusively via the `x-api-token` header with `read_access: admin` and encrypted `secret_fields`).
- **Tighten-Only CRM Guardrails:** Mutating tools require human approval (`approval: { required: true, approve_all: true }`), `ACCESS.WRITE`, `access_mode == "read_write"`, explicit `confirm: true`, pipeline allowlist enforcement (`allowed_pipeline_ids` intersection), and pre-dispatch `max_deal_value` checks (`min(workspace, connection)`).
- **Data Sync & Automations:** Pullable `pipedrive_deals`, `pipedrive_persons`, and `pipedrive_organizations` sources (API v2 cursor pagination + `updated_since` + bounded deterministic watermarks + `reconcile.pull_keys`), plus the `pipedrive_deal` writable sink (`at_most_once` upsert with strict `dest_ref` validation and `UNCERTAIN` handling on ambiguous post-2xx responses).
- **Webhook Security:** Zero-egress `verify_webhook_request` supporting constant-time HTTP Basic auth and shared webhook secret verification, plus pure zero-policy `normalize_webhook_payload` for Pipedrive Webhooks v2 (`meta`, `data`, `previous`).

## Local Verification

```bash
make -C pipedrive lockrefresh
make -C pipedrive lint
make -C pipedrive test
make -C pipedrive test-pg
```
