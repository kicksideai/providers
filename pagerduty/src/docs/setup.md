<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# PagerDuty Setup and REST API v2 Credentials

This guide explains how to configure a `kickside/pagerduty` connection for read-only incident monitoring or approval-gated incident response against PagerDuty REST API v2 (`https://api.pagerduty.com` for US or `https://api.eu.pagerduty.com` for EU).

## Choose an API Key Type

PagerDuty supports two REST API v2 credential types, and `kickside/pagerduty` supports both transparently (including `test_connection` via `GET /abilities`):

- **General Access REST API Key (Account-Level):** Created in **Integrations → API Access Keys → Create New API Key**. Choose **Read-Only** for monitoring connections (`access_mode: read_only`) or **Full Access** for response connections (`access_mode: read_write`). Account-level keys always require a valid PagerDuty user email in the `From` header on write calls.
- **User API Token (User-Level):** Created in **My Profile → User Settings → Create API User Token**. Inherits the user's PagerDuty role permissions.

## Connection Fields

Configure the connection under **Connections → PagerDuty**:

- **PagerDuty REST API v2 token (`api_token`):** Required. Encrypted in private component storage and sent exclusively as `Authorization: Token token=<api_token>` with `Accept: application/vnd.pagerduty+json;version=2`.
- **Default From email (`from_email`):** Optional for `read_only`, strongly recommended for `read_write`. PagerDuty REST API v2 requires a `From` header identifying an active PagerDuty user email for triggering, acknowledging, resolving, reassigning, commenting on incidents, or scheduling maintenance windows. Individual write calls may also override `from_email`.
- **Service region (`region`):** Defaults to `us` (`https://api.pagerduty.com`). Select `eu` (`https://api.eu.pagerduty.com`) for accounts hosted in the PagerDuty EU service region.
- **Access mode (`access_mode`):** Defaults to `read_only`. Switch to `read_write` only when agents or automations should perform approval-gated mutations.
- **Allowed service IDs (`allowed_service_ids`):** Optional comma-separated list of PagerDuty service IDs (for example `P1234AB, P5678CD`). Restricts all incident, service, and maintenance window reads and writes to those services.
- **Webhook v3 signing secret (`webhook_secret`):** Optional advanced field. Used by `verify_webhook_signature` to authenticate PagerDuty Webhooks v3 deliveries via `X-PagerDuty-Signature`.
- **Request timeout (`timeout_seconds`):** Optional advanced field (`5` to `120` seconds, default `15`).

## Verifying Connectivity and Discovering Resources

- Run **Test Connection** to invoke `GET /abilities`, confirming token validity without relying on `/users/me` (which account-level keys reject).
- Use **Discover Resources** to browse PagerDuty services (`pagerduty_service`), escalation policies (`pagerduty_escalation_policy`), and schedules (`pagerduty_schedule`) with lossless cursor pagination and search filtering.
