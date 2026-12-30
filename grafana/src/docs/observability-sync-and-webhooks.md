<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Grafana Observability Sync, Writable Annotation Sink, and Webhooks

`kickside/grafana` provides three pullable Data Sync sources, one idempotent `at_most_once` writable annotation sink, and two decoupled webhook helpers for Grafana Unified Alerting.

## Pullable Data Sync Sources

All three sources implement `kickside.data:pullable`, use non-bricking cursors, and emit deterministic `source_version` values. Dashboards and annotations publish `reconcile.pull_keys`; alerts do not, because Grafana cannot list resolved alerts.

- **Grafana Dashboards (`kickside.grafana.source:grafana_dashboards`):**
  - Pulls dashboards via `GET /api/search?type=dash-db` with complete-pass pagination (`coverage.mode = "complete"`).
  - Supports optional `folder_uid`, `tag`, and `query` filters while enforcing `allowed_folder_uids`.
  - Computes a deterministic SHA-256 `source_version` over stable dashboard metadata fields (`uid`, `title`, `folder_uid`, `url`, `is_starred`, sorted `tags`).
- **Grafana Alerts (`kickside.grafana.source:grafana_alerts`):**
  - Pulls active Alertmanager v2 alerts via `GET /api/alertmanager/grafana/api/v2/alerts` (`coverage.mode = "complete"`).
  - Supports optional `active`, `silenced`, and Alertmanager `filter` matcher configuration.
  - Keys each item by `grafana:alert:<fingerprint>` with a deterministic `source_version` combining fixed-width UTC RFC3339NANO `updated_at`, alert state, and label hash.
- **Grafana Annotations (`kickside.grafana.source:grafana_annotations`):**
  - Pulls annotations incrementally via `GET /api/annotations` (`coverage.mode = "delta"`).
  - Walks Grafana's descending (`epoch_end DESC, epoch DESC`) pages backward via `to_ms` down to the pass floor and commits `watermark_ms` only once the pass completes, preventing silent data loss when more than `limit` annotations exist and handling region annotations (`timeEnd`) and same-millisecond ties deterministically.
  - Supports optional `dashboard_uid` (required when `allowed_folder_uids` is configured), `tag`, `type` (`annotation` or `alert`), and `backfill_since` (RFC3339 or Unix seconds/milliseconds).

## Writable Annotation Sink

`kickside.grafana.sink:grafana_annotation` (`kickside.grafana.sink:grafana_annotation_sink`) creates deployment, rollback, or incident annotations via `POST /api/annotations` with `delivery: at_most_once` and `operations: { upsert: {} }`.

- **Configuration:** Requires `connection_id`, with optional pinned `dashboard_uid` and comma-separated `default_tags`.
- **Idempotent `dest_ref` protection:** When a resync supplies a `dest_ref` matching the target connection `base_origin` and `dashboard_uid`, the sink returns `{ success = true, result = "noop", dest_ref = ... }` with zero outbound HTTP requests.
- **Structured `at_most_once` error semantics:**
  - Pre-send `read_only`, `allowed_folder_uids`, or component `PERMISSION_DENIED` refusals return `DataError` with `code = "permission_denied"`, `retriable = false`, `scope = "connection"`.
  - Post-2xx ambiguous or malformed responses (such as missing annotation ID or truncated JSON) return `DataError` with `code = "provider_unavailable"`, `retriable = true`, `scope = "provider"` so KickSide's `round/write.lua` transitions the ledger entry to `UNCERTAIN` with zero automatic retry.

## Grafana Alerting Webhooks

Webhook processing is split across two isolated contract methods on `kickside.grafana:client`:

- **`verify_webhook_request` (zero-egress, secret-isolated):**
  - Reads `webhook_secret` from encrypted connection `private_context` or falls back to admin-only `kickside.grafana.settings:webhook_secret`.
  - Supports constant-time HMAC-SHA256 verification of `X-Grafana-Alerting-Signature` or `X-Grafana-Signature` (64-hex digest with optional `sha256=` prefix). When `X-Grafana-Alerting-Signature-Timestamp`, `X-Grafana-Alerting-Timestamp`, or `X-Grafana-Timestamp` is supplied, signs `<timestamp>:<raw_body>` and enforces an anti-replay window (`max_age_seconds`, default `300`).
  - Also supports constant-time `Authorization: Bearer <webhook_secret>` verification for Grafana Webhook contact points configured with Bearer credentials.
- **`normalize_webhook_event` (pure, zero-policy):**
  - Parses Grafana Unified Alerting webhook JSON payloads (`status`, `receiver`, `orgId`, `groupKey`, `externalURL`, `groupLabels`, `commonLabels`, `commonAnnotations`, and `alerts`) into normalized incident metadata with `firing_count` and `resolved_count`.

```json
{
  "receiver": "kickside-webhook",
  "status": "firing",
  "orgId": 1,
  "alerts": [
    {
      "status": "firing",
      "fingerprint": "a1b2c3d4e5f6",
      "labels": { "alertname": "HighErrorRate", "severity": "critical" },
      "annotations": { "summary": "API 5xx rate above 5%" },
      "startsAt": "2026-12-29T18:00:00Z"
    }
  ]
}
```
