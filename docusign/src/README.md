<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/docusign

`kickside/docusign` connects KickSide to the **DocuSign eSignature REST API v2.1** via OAuth2 (`kickside/oauth`) or manual access-token connections with regional `base_uri` resolution, recipient domain guardrails, approval-gated envelope operations, DocuSign Connect HMAC-SHA256 webhook verification, pullable automation sources, and an idempotent writable envelope sink.

## Features

- **Dual authentication:** Supports both OAuth2 Authorization Code Grant (`kickside.docusign.oauth:provider` for Production `account.docusign.com` and `kickside.docusign.oauth:provider_demo` for Developer Demo `account-d.docusign.com`, each with isolated OAuth credentials and default account IDs, scopes `signature extended`, PKCE S256, automatic 401 token refresh) and manual access-token connections (`kickside.docusign.connection:connection`).
- **Regional account discovery:** Automatically resolves `account_id` and regional `base_uri` (`https://(demo|[a-z0-9-]+).docusign.net`) from `/oauth/userinfo` while strictly validating every returned origin.
- **Role-tiered tools and MCP presets:** Ships 7 read-only tools (`docusign_reader` / `preset.reader`), 3 approval-gated sending tools (`docusign_sender` / `preset.sender`), and 4 full operator tools including voiding (`docusign_operator` / `preset.operator`).
- **Automation sources and sink:** Includes `docusign_envelopes` and `docusign_templates` pullable sources (`kickside.data:pullable` with `reconcile.pull_keys`) and the `docusign_envelope` idempotent writable sink (`kickside.data:writable`).
- **DocuSign Connect webhooks:** Provides secret-isolated `verify_webhook_signature` (multi-key HMAC-SHA256 base64 `X-DocuSign-Signature-1..N` with constant-time comparison) and pure metadata-only `normalize_webhook_payload`.

## Security Highlights

- Never trusts user-writable `public_meta` for provider identity, connection state, access mode, regional endpoints, or recipient allowlists.
- Enforces `access_mode == "read_write"`, component `ACCESS.WRITE`, `approval: { required: true, approve_all: true }`, explicit `confirm: true`, and `allowed_recipient_domains` before outbound mutations.
- Pins outbound HTTPS traffic to DocuSign userinfo and regional eSignature REST API v2.1 account endpoints, refuses redirects, suppresses upstream `5xx` bodies, and redacts tokens and JWTs.

## Documentation

After installing `kickside/docusign`, read the bundled guides in KickSide Docs:

- `connectors/docusign/setup.md`
- `connectors/docusign/safety-model.md`
- `connectors/docusign/envelopes-and-webhooks.md`
