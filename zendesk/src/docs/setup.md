<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Zendesk Connector Setup and API Token Configuration

Connect a Zendesk Support and Help Center account to KickSide using a dedicated Zendesk API token.

## 1. Create a Zendesk API Token

1. Sign in to **Zendesk Admin Center** as an administrator.
2. Navigate to **Apps and integrations → APIs → Zendesk API**.
3. Under the **Settings** tab, enable **Token access**.
4. Select **Add API token**, give it a clear description (for example `kickside-support-connector`), and copy the generated token immediately.
5. Prefer dedicating a service-agent account (for example `kickside-bot@yourcompany.com`) with only the group memberships needed for your workflows.

## 2. Configure the Connection in KickSide

Open **Connections → New Connection → Zendesk** (`kickside.zendesk.connection:connection`) and configure these fields:

- **`subdomain`** (required): Subdomain from `https://<subdomain>.zendesk.com`. Strictly validated against `^[a-z0-9][a-z0-9-]*$`.
- **`email`** (required): Zendesk agent or admin email authenticated via `{email}/token` HTTP Basic authentication.
- **`api_token`** (required): Stored encrypted in private component context (`read_access: admin`) and never returned to callers.
- **`access_mode`** (optional, default `read_only`): Keep `read_only` for search, dashboards, and KB10 Help Center sync. Switch to `read_write` only when enabling approval-gated triage notes or ticket updates.
- **`allow_public_replies`** (optional, default `false`): Leave unchecked so agents can only write private internal notes.
- **`allowed_group_ids`** (optional): Comma-separated numeric Zendesk group IDs (for example `1001,1002`). When configured, every ticket read, search, comment/metrics lookup, and write is restricted exclusively to tickets in those support groups.
- **`timeout_seconds`** (optional, advanced, default `"15"`): Per-request HTTP timeout in seconds (`5`–`120`).

## 3. Verify Connectivity and Discover Groups

- Click **Test Connection** to invoke `GET /api/v2/users/me.json` and verify the authenticated agent identity and subdomain.
- Click **Discover Resources** to list available Zendesk support groups (`zendesk_group`) and views (`zendesk_view`), making it easy to copy numeric group IDs into `allowed_group_ids`.
