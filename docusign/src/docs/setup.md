<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# DocuSign Connector Setup and Authentication

`kickside/docusign` connects KickSide to the DocuSign eSignature REST API v2.1 using either OAuth2 Authorization Code Grant (recommended for automatic token refresh) or a manual access-token connection.

## 1. Option A: OAuth2 Connection (Recommended)

1. In DocuSign **Settings → Apps and Keys**, create an Integration Key with **Authorization Code Grant** enabled and generate a Secret Key.
2. Add your KickSide OAuth callback URL to the Integration Key's Redirect URIs.
3. Configure workspace credentials in KickSide **Settings → Integrations → DocuSign** (`kickside.docusign.oauth`):
   - `client_id` — DocuSign Production Integration Key (stored encrypted, `read_access: admin`, also readable from `DOCUSIGN_CLIENT_ID`).
   - `client_secret` — DocuSign Production Secret Key (stored encrypted, `read_access: admin`, also readable from `DOCUSIGN_CLIENT_SECRET`).
   - `demo_client_id` — DocuSign Developer Demo Integration Key (stored encrypted, `read_access: admin`, also readable from `DOCUSIGN_DEMO_CLIENT_ID`).
   - `demo_client_secret` — DocuSign Developer Demo Secret Key (stored encrypted, `read_access: admin`, also readable from `DOCUSIGN_DEMO_CLIENT_SECRET`).
   - `default_account_id` — Optional Production DocuSign Account ID (GUID) to pin when a user belongs to multiple Production accounts. Leave blank to select the account marked `is_default: true` in `/oauth/userinfo`.
   - `demo_default_account_id` — Optional Developer Demo DocuSign Account ID (GUID) to pin for Demo OAuth connections (`docusign-demo`). Leave blank to select the user's default Demo account.
   - `access_mode` — Workspace-wide default `"read_only"` (default) or `"read_write"` (applies to both Production and Demo OAuth connections).
   - `allowed_recipient_domains` — Optional workspace-wide comma-separated list of permitted recipient email domains (for example `acme.com, partners.acme.com`; applies to both Production and Demo OAuth connections).
   - `timeout_seconds` — Workspace-wide outbound HTTP timeout in seconds (`5` to `120`, default `15`).
   - `connect_hmac_key` — Optional DocuSign Production Connect HMAC-SHA256 signing key (`read_access: admin`, used only for Production OAuth connections).
   - `demo_connect_hmac_key` — Optional DocuSign Developer Demo Connect HMAC-SHA256 signing key (`read_access: admin`, used only for Demo OAuth connections).
4. Choose the matching OAuth2 provider in KickSide **Connections**:
   - **DocuSign** (`kickside.docusign.oauth:provider`, `oauth_provider: docusign`) uses `client_id` / `client_secret`, `default_account_id`, and `connect_hmac_key`, authorizes against Production (`https://account.docusign.com/oauth/auth`, `https://account.docusign.com/oauth/token`), and resolves accounts via `https://account.docusign.com/oauth/userinfo`.
   - **DocuSign (Demo)** (`kickside.docusign.oauth:provider_demo`, `oauth_provider: docusign-demo`) uses `demo_client_id` / `demo_client_secret`, `demo_default_account_id`, and `demo_connect_hmac_key`, authorizes against Developer Demo (`https://account-d.docusign.com/oauth/auth`, `https://account-d.docusign.com/oauth/token`), and resolves accounts via `https://account-d.docusign.com/oauth/userinfo`.
   - Production and Demo OAuth credentials, default account IDs, and Connect HMAC keys are isolated per environment so both environments can run simultaneously in the same workspace without credential collision or cross-environment webhook signature verification. Workspace policy controls (`access_mode`, `allowed_recipient_domains`, `timeout_seconds`) apply workspace-wide across both Production and Demo OAuth connections. Both providers request default scopes `signature extended` and derive the `/oauth/userinfo` environment directly from the connected provider.

## 2. Option B: Manual Access-Token Connection

For short-lived testing or externally managed OAuth tokens, configure **Connections → DocuSign**:

- `access_token` — Required DocuSign OAuth2 access token with `signature` scope (stored in encrypted private component context).
- `environment` — `"production"` or `"demo"` (used when resolving `/oauth/userinfo`).
- `account_id` — Optional explicit DocuSign Account ID.
- `base_uri` — Optional explicit regional DocuSign origin matching `https://(demo|[a-z0-9-]+).docusign.net`.
- `access_mode` — `"read_only"` (default) or `"read_write"`.
- `allowed_recipient_domains` — Optional comma-separated recipient domain allowlist.
- `connect_hmac_key` *(advanced)* — Optional DocuSign Connect HMAC-SHA256 secret stored in encrypted private component context.
- `timeout_seconds` *(advanced)* — Outbound HTTP timeout (`5` to `120`, default `15`).

## 3. Regional Base URI Resolution

DocuSign accounts live on regional hosts (`na1.docusign.net`, `na2.docusign.net`, `eu.docusign.net`, `au.docusign.net`, `demo.docusign.net`, and similar regional shards). When `account_id` or `base_uri` is not pinned explicitly on a manual connection, KickSide calls `GET /oauth/userinfo` on `account.docusign.com` (production) or `account-d.docusign.com` (demo), selects either the configured `account_id` or the user's `is_default: true` account, and validates the returned `base_uri` strictly against `^https://(demo|[a-z0-9-]+)\.docusign\.net(:443)?$`. If no matching account is returned or the origin fails validation, the call fails closed.

## 4. Testing and Resource Discovery

- `test_connection` resolves the regional account context and calls `GET {base_uri}/restapi/v2.1/accounts/{account_id}` to confirm live API access.
- `discover_resources` lists the active DocuSign account and paginated templates (`selectable = true`) with cursor pagination (`next_cursor`) and propagates upstream errors instead of returning silently empty lists.
