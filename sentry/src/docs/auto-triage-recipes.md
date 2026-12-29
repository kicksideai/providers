<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Sentry Auto-Triage Recipes (Linear, Work, KB10 & Inbox)

`kickside/sentry` is designed to compose cleanly with KickSide Automations, Workflows, Dashboards, Inbox Reviews, Work, Linear, and KB10 runbooks.

## Recipe 1: Automated Issue Triage Pipeline (`sentry_issues` → `block.triage_issue` → Inbox / Linear / Work)

1. Create a **Data Sync** automation triggered by the **`Sentry Issues`** source (`kickside.sentry.source:sentry_issues`):
   - `query`: `is:unresolved level:error` (or `is:unresolved is:unassigned`)
   - `environment`: `production`
   - `project`: optional project slug
2. Route each incoming issue into a Workflow starting with **`Sentry Issue Triage`** (`kickside.sentry.block:block.triage_issue`):
   - Pass `input.issue_id = item.payload.id`.
   - Configure `critical_user_threshold` (default `25`) and `critical_event_threshold` (default `100`).
3. Fan out by deterministic output port:
   - **`critical` port**: Open a high-priority **Inbox Review** with `output.triage_markdown`, post an urgent Slack alert, and create an urgent Linear or Work ticket linking the culprit and top in-app stack frames.
   - **`standard` port**: Create or update a deduplicated **Work** or **Linear** ticket using `item_key` (`sentry:issue:<org>:<id>`), and optionally search **KB10** runbooks matching `output.latest_event.exception_type` or `output.issue.culprit` to attach remediation steps.
   - **`noise` port**: Batch or skip without waking on-call engineers.

## Recipe 2: Release Health Dashboard (`sentry_releases` → Dashboards)

1. Attach the **`Sentry Releases`** source (`kickside.sentry.source:sentry_releases`) to a Dashboard dataset.
2. Track `new_groups`, `commit_count`, `deploy_count`, and `last_deploy_environment` across releases to spot regressions immediately after production deploys.
3. Initial backfills (`since` unset) and reconcile key sweeps walk the full release catalog; incremental delta ticks (`since` set) bound consecutive empty historical pages to 3 (`MAX_INCREMENTAL_EMPTY_PAGES = 3`) so recent older releases that receive a new deploy are still captured without rescanning ancient release history on every tick.

## Recipe 3: Human-in-the-Loop Incident Resolution (`sentry_triage` + KB10)

1. Attach the **`Sentry Triage`** (`sentry_triage`) capability alongside **`KB10`** to an on-call triage agent.
2. The agent inspects the issue (`SentryGetIssue`, `SentryGetLatestEvent`, `SentryGetReleaseHealth`), cross-references KB10 incident runbooks, and proposes a triage comment (`SentryAddComment`) or assignment (`SentryAssignIssue`).
3. Every write action pauses for human approval in Inbox; resolving or ignoring an issue with `SentryUpdateIssueStatus` additionally requires explicit `confirm: true`.
