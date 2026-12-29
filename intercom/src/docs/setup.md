<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Intercom Connector Setup and Regional Configuration

`kickside/intercom` connects KickSide to the Intercom REST API v2.11 across US, EU, and AU workspaces with encrypted admin-only credential storage, least-privilege capabilities, incremental sync sources, and an idempotent conversation-note sink.

## 1. Prerequisites in Intercom Developer Hub

1. Open your Intercom workspace in **Developer Hub** and create or select an internal app.
2. Under **Configure -> Authentication**, copy the workspace **Access Token** (`access_token`). Grant only the scopes needed for your workflow (for example, read-only scopes for reporting and sync, or conversation and contact write scopes for support triage).
3. If you verify Intercom webhooks in KickSide, note the app **Client Secret** (`client_secret`) from **Basic Information**.
4. Identify your workspace hosting region:
   - **US** (`us`) uses `https://api.intercom.io`
   - **EU** (`eu`) uses `https://api.eu.intercom.io`
   - **AU** (`au`) uses `https://api.au.intercom.io`

## 2. Creating the Connection in KickSide

Open **Connections -> Intercom** and supply the following private connection fields:

- **Intercom Access Token (`access_token`, required):** Stored in encrypted admin-protected private context (`read_access: admin`). Never exposed to agents, tools, or logs.
- **Workspace region (`region`, optional, default `us`):** Choose `us`, `eu`, or `au`. Every API request is pinned strictly to that region's HTTPS:443 origin.
- **Access mode (`access_mode`, optional, default `read_only`):** Leave as `read_only` for inspection and pullable syncs. Switch to `read_write` only when enabling approval-gated support actions or the writable conversation-note sink.
- **Default Admin ID (`default_admin_id`, optional):** Intercom Admin ID used as the default author for internal notes, public replies, conversation state updates, and tagging when a caller does not pass an explicit `admin_id`.
- **App Client Secret (`client_secret`, optional, advanced):** Stored in encrypted admin-protected private context for constant-time HMAC-SHA1 verification of `X-Hub-Signature`.
- **Request timeout (`timeout_seconds`, optional, advanced, default `"15"`):** Integer string from `"5"` to `"120"`. Invalid or out-of-range values fail closed instead of clamping silently.

## 3. Verifying Connectivity and Resource Discovery

1. Run **Test Connection** (`test_connection`) to verify your token against `GET /me` with header `Intercom-Version: 2.11`. KickSide returns normalized workspace metadata (`app_id_code`, `app_name`, `region`, `access_mode`, and whether `client_secret` is configured).
2. Run **Discover Resources** (`discover_resources`) to enumerate workspace **Teams**, **Admins**, **Tags**, and paginated **Help Center Collections** (`selectable = true`). Discovery fails fast on upstream errors and never silently returns partial empty results.

## 4. Assigning Capabilities and MCP Presets

Choose the narrowest capability tier for each agent or MCP client:

- **Intercom Reader (`intercom_reader` / `preset.reader`):** 9 read-only tools (`IntercomGetWorkspace`, `IntercomListConversations`, `IntercomGetConversation`, `IntercomSearchConversations`, `IntercomListContacts`, `IntercomGetContact`, `IntercomListCompanies`, `IntercomListArticles`, `IntercomListAdmins`) requiring only `state.read`.
- **Intercom Support (`intercom_support` / `preset.support`):** All 9 read tools plus 4 approval-gated conversation actions (`IntercomAddInternalNote`, `IntercomReplyConversation`, `IntercomUpdateConversationState`, `IntercomTagConversation`) without contact creation or update permissions.
- **Intercom Operator (`intercom_operator` / `preset.operator`):** Full read access plus all 5 approval-gated write tools including `IntercomCreateOrUpdateContact`.
