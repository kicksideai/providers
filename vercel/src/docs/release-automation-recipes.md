<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Vercel Release Dashboards and GitHub → Vercel → Sentry → Inbox Rollback Recipes

`kickside/vercel` registers the `kickside.vercel.source:deployments` automation port (`kickside.data:pullable`), enabling composable release observability and automated incident triage across KickSide modules.

## 1. Release Velocity Dashboard

1. Create a **Data Sync** using source `kickside.vercel.source:deployments`.
2. Bind your `read_only` Vercel connection (optionally scoped to `target: production` or a specific `project_id`).
3. Route records into a Dashboard dataset tracking:
   - Deployment state distribution (`READY`, `ERROR`, `CANCELED`, `BUILDING`)
   - Build duration (`ready_at - created_at`)
   - Commit SHA (`git_sha`), branch (`git_ref`), and author (`creator`)

## 2. Slack / Microsoft Teams Deployment Alerts

1. Attach a **Data Sync** on `kickside.vercel.source:deployments` with `target: production` and `state: ERROR` (or filter inside a transform for `payload.state == "ERROR"`).
2. Send formatted alerts to Slack or Microsoft Teams containing `payload.name`, `payload.git_ref`, `payload.git_sha`, `payload.error_code`, and `payload.inspector_url`.

## 3. GitHub → Vercel → Sentry → Inbox Rollback Recipe

Compose GitHub, Vercel, Sentry, and KickSide Inbox into an end-to-end safe rollback workflow:

1. **Trigger:** Data Sync polls `kickside.vercel.source:deployments` (`target: production`) and triggers a triage Workflow whenever a deployment enters `READY` or `ERROR`.
2. **Inspect build & commit context:**
   - If `state == "ERROR"`, call `VercelGetDeploymentEvents` to capture redacted build failure logs and `GitHubRead` (`get_pull` / `list_pull_files`) using `git_sha` to identify the offending commit.
   - If `state == "READY"`, correlate post-release error spikes in **Sentry** tagged with `git_sha`.
3. **Locate last healthy release:** Call `VercelListDeployments` (`project_id`, `target: "production"`, `state: "READY"`) to identify the previous known-good `deployment_id`.
4. **Human-approved rollback via Inbox:** Under a `vercel_deployer` capability bound to a `read_write` connection (scoped via `allowed_project_ids`), propose `VercelRollbackDeployment` with `{ project_id, deployment_id, confirm: true }`.
5. **Approval gate:** Because `VercelRollbackDeployment` declares `approval: { required: true, approve_all: true }`, KickSide routes the rollback request to **Inbox** with the build logs, GitHub diff summary, and Sentry error delta so an on-call engineer approves with one click.
