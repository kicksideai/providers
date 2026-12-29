<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Sentry Setup and Internal Integration Token Scopes

Use a **Sentry Internal Integration** (preferred over personal User Auth Tokens) so tokens are organization-owned, rotate cleanly, and carry least-privilege permissions.

## Creating an Internal Integration in Sentry

1. Open **Sentry → Settings → Developer Settings → Custom Integrations → Create New Integration → Internal Integration**.
2. Name it `KickSide Observability`.
3. Configure minimal permission scopes matching your connection's `access_mode`:

### Read-only scopes (`access_mode = read_only`, default)

- **Organization: Read** (`org:read`) — `test_connection`, `get_organization`
- **Project: Read** (`project:read`) — `list_projects`, `discover_resources`, org-wide `list_alert_rules` project discovery
- **Issue & Event: Read** (`event:read`) — `list_issues`, `get_issue`, `get_latest_event`, `sentry_issues` source, `block.triage_issue`
- **Release: Read** (`project:releases` read) — `list_releases`, `get_release_health`, `sentry_releases` source
- **Alerts: Read** (`alerts:read`) — `list_alert_rules` (via documented per-project `/api/0/projects/{org}/{project}/rules/`; when `project` is omitted, scans up to 10 projects and 5 pages per project, reporting `projects_truncated` and per-project `warnings` for any 403/404 or truncated project)

### Optional write scopes (`access_mode = read_write`)

- **Issue & Event: Write** (`event:write`) — approval-gated `SentryAssignIssue`, `SentryAddComment`, `SentryUpdateIssueStatus`
- **Release: Admin** (`project:releases`) — approval-gated `SentryCreateDeploy`

4. Copy the generated **Token** (`sntrys_...`) and, if using webhooks, the **Client Secret**.

## Configuring the KickSide Connection

In **Connections → Sentry**:

- **Auth token (`auth_token`)**: Stored encrypted in private component context; redacted from all errors and never returned to callers.
- **Organization slug (`organization_slug`)**: Exact slug from `https://<org>.sentry.io` or `https://sentry.io/organizations/<org>/`.
- **Region URL (`region_url`)**: Select `https://sentry.io` (default), `https://us.sentry.io`, or `https://de.sentry.io`. Outbound requests are strictly enforced to `https:443` on `sentry.io` or `*.sentry.io`.
- **Access mode (`access_mode`)**: Leave as `read_only` unless agents need approval-gated issue updates or deploy markers.
- **Allowed project slugs (`allowed_projects`)**: Optional comma-separated allowlist (for example `backend-api, billing-worker`). When set, **all** reads, events, triage mutations, and deploy markers outside the allowlist are denied with `PERMISSION_DENIED`.
- **Timeout (`timeout_seconds`)**: Advanced setting (`"5"`–`"120"` seconds, default `"15"`).
