<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/sentry

Sentry error monitoring and release health connection provider for KickSide targeting the official **Sentry REST API v0** (`https://sentry.io`, `https://us.sentry.io`, `https://de.sentry.io`).

This module installs independently into a [KickSide](https://kickside.ai) host and provides:

- **Typed Service Contract (`kickside.sentry:client`)** — 8 read operations, 4 write operations (gated by `ACCESS.WRITE`, `access_mode == "read_write"`, and `allowed_projects`), and constant-time HMAC-SHA256 `verify_webhook_signature` without ever exposing raw tokens or webhook secrets.
- **Agent Capabilities & MCP Presets** — `sentry_reader`, `sentry_triage`, and `sentry_operator` traits plus `preset.reader` and `preset.operator` MCP presets.
- **Pullable Automation Sources (`kickside.data:pullable`)** — `sentry_issues` (sync unresolved/filtered issues to Work, Linear, GitHub, or alerts) and `sentry_releases` (feed Dashboards with release velocity and health).
- **Composite Triage Workflow Block (`kickside.block/v1`)** — `block.triage_issue` fetches issue metadata, latest event stack trace, and release/culprit context, classifies severity into `critical`, `standard`, or `noise` output ports (plus `failed`), and outputs ready-to-route Markdown for Inbox Reviews, Work, Linear, or Slack.
- **Embedded Documentation** — `wippy.documentation.page` guides for Internal Integration token scopes, webhook HMAC verification, and auto-triage recipes.

## Quick start

1. Create a Sentry **Internal Integration** (recommended) or Auth Token in **Sentry → Settings → Developer Settings → Custom Integrations** with least-privilege scopes (`org:read`, `project:read`, `event:read`, `alerts:read`; add `event:write` and `project:releases` only for `read_write` connections).
2. In **Connections → Sentry**, configure:
   - **Auth token** (`auth_token`): Stored encrypted in private component context; never returned to callers.
   - **Organization slug** (`organization_slug`): Your Sentry organization slug (for example `acme-corp`).
   - **Region URL** (`region_url`): `https://sentry.io` (default), `https://us.sentry.io`, or `https://de.sentry.io`.
   - **Access mode** (`access_mode`): `read_only` (default, recommended) or `read_write` (permits approval-gated issue updates, comments, assignments, and deploy markers).
   - **Allowed projects** (`allowed_projects`): Optional comma-separated project slugs restricting all reads and writes to an explicit allowlist.
   - **Advanced**:
     - `webhook_secret`: Optional Sentry Internal Integration client secret for `Sentry-Hook-Signature` HMAC-SHA256 verification.
     - `timeout_seconds`: HTTP request timeout in seconds (`5`–`120`, default `15`).

## Agent capabilities and MCP presets

| Capability / Preset | Tools | Scopes | Approval |
| --- | --- | --- | --- |
| **Sentry Reader** (`sentry_reader` / `preset.reader`) | `SentryGetOrganization`, `SentryListProjects`, `SentryListIssues`, `SentryGetIssue`, `SentryGetLatestEvent`, `SentryListReleases`, `SentryGetReleaseHealth`, `SentryListAlertRules` | `state.read` | Read-only |
| **Sentry Triage** (`sentry_triage`) | All 8 read tools + `SentryAssignIssue`, `SentryAddComment`, `SentryUpdateIssueStatus` | `state.read`, `state.write` | `approval.required: true` on all write tools (`confirm: true` required to resolve/ignore) |
| **Sentry Operator** (`sentry_operator` / `preset.operator`) | All 8 read tools + `SentryAssignIssue`, `SentryAddComment`, `SentryUpdateIssueStatus`, `SentryCreateDeploy` | `state.read`, `state.write` | `approval.required: true` on all 4 write tools |

## Security guarantees

- **Strict HTTPS:443 origin allowlist:** Outbound HTTP functions enforce `deny_private_http` and `deny_plain_http` policies, and `url_guard` allows only `https://sentry.io` and `https://*.sentry.io` on port `443` while rejecting userinfo, fragments, backslashes, and path traversal.
- **Token & 5xx redaction:** Auth tokens, webhook secrets, `sntrys_*` / `sntryu_*` tokens, `Bearer ...` headers, and raw 5xx upstream response bodies are redacted before returning errors.
- **Least-privilege exact-ID policies:** `module_access`, `module_runtime`, `reader_tools`, and `operator_tools` enumerate every entry ID explicitly with zero `*` wildcards.
- **Project allowlist & read-only default:** Connections default to `read_only`; writes require `ACCESS.WRITE`, `access_mode == "read_write"`, human approval, and pass `allowed_projects` verification before mutating Sentry.

## Development

```sh
make -C sentry lockrefresh
make -C sentry lint test
make -C sentry test-pg
```

See [src/README.md](src/README.md) for registry namespaces, contracts, automation ports, and workflow blocks.
