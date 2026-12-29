<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/grafana

Connect Grafana Cloud or self-hosted HTTPS Grafana instances (HTTP API v11/v12) to KickSide for observability and incident investigation. Inspect dashboards, datasources, Unified Alerting rules, active Alertmanager alerts, silences, and annotations; run bounded PromQL queries through Prometheus datasources; execute approval-gated annotation and silence actions; verify Grafana Alerting webhooks; pull dashboards, alerts, and annotations into automations; and write idempotent annotations through a writable sink.

## Capabilities

- **Connection (`kickside.grafana.connection:connection`):** Admin-protected private context storing `base_url`, `service_account_token`, optional `webhook_secret`, optional `org_id` (`X-Grafana-Org-Id`), `access_mode` (`read_only` default or `read_write`), optional `allowed_datasource_uids`, optional `allowed_folder_uids`, `max_query_range_seconds` (default `86400`, max `2592000`), `max_silence_duration_seconds` (default `86400`, max `604800`), and `timeout_seconds` (`5`–`120`).
- **Workspace Guardrails (`kickside.grafana.settings`):** Admin-validated workspace defaults with tighten-only precedence over per-connection settings, plus an admin-only `webhook_secret` fallback.
- **Typed Client Contract (`kickside.grafana:client`):** 8 read methods, 3 write methods, secret-isolated zero-egress `verify_webhook_request` (constant-time Bearer or HMAC-SHA256 verification), and pure metadata-only `normalize_webhook_event`.
- **Agent Traits & MCP Presets (`kickside.grafana.traits`):**
  - `grafana_reader` / `preset.reader`: 8 read-only observability tools (`state.read`).
  - `grafana_responder` / `preset.responder`: 8 read tools + approval-gated `grafana_create_annotation` and `grafana_create_silence`.
  - `grafana_operator` / `preset.operator`: full read access + all 3 approval-gated write tools including `grafana_expire_silence`.
- **Pullable Automation Sources (`kickside.grafana.source`):**
  - `grafana_dashboards` (`GET /api/search?type=dash-db` paginated complete pass with `reconcile.pull_keys`).
  - `grafana_alerts` (`GET /api/alertmanager/grafana/api/v2/alerts` complete snapshot with `reconcile.pull_keys`).
  - `grafana_annotations` (`GET /api/annotations` incremental millisecond watermark pull with same-millisecond tie tracking and `reconcile.pull_keys`).
- **Writable Annotation Sink (`kickside.grafana.sink:grafana_annotation`):** Posts deployment or incident annotations with `at_most_once` delivery, strict `dest_ref` noop idempotency, and safe `UNCERTAIN` handling on ambiguous post-2xx responses.
- **Embedded Documentation (`kickside.grafana.docs`):** Setup, safety model, and observability sync/webhook guides under `connectors/grafana/`.

## Verification

```bash
make -C grafana lockrefresh
make -C grafana lint
make -C grafana test
make -C grafana test-pg
```
