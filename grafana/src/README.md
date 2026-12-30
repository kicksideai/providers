<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/grafana

Connect your Grafana instance (Grafana Cloud or self-hosted HTTPS Grafana v11/v12) to KickSide to investigate incidents with dashboards, PromQL metrics, Unified Alerting rules, Alertmanager alerts, silences, and annotations, execute approval-gated operational writes, verify Grafana Alerting webhooks, and automate observability data syncs.

## What this module provides

- **Connection (`kickside.grafana.connection:connection`):** Stores `service_account_token` and optional `webhook_secret` in encrypted admin-protected component private context (`read_access: admin`). Supports strict HTTPS `base_url` origins (with optional base path prefix), optional multi-org `org_id` (`X-Grafana-Org-Id`), `read_only` (default) vs `read_write` access modes, `allowed_datasource_uids`, `allowed_folder_uids`, bounded `max_query_range_seconds` (`60`–`2592000`), bounded `max_silence_duration_seconds` (`60`–`604800`), and `timeout_seconds` (`5`–`120`).
- **Workspace settings (`kickside.grafana.settings`):** Global admin-validated defaults (`access_mode`, `allowed_datasource_uids`, `allowed_folder_uids`, `max_query_range_seconds`, `max_silence_duration_seconds`, `timeout_seconds`) enforced with tighten-only precedence, plus optional admin-only `webhook_secret` (`read_access: admin`).
- **Typed client contract (`kickside.grafana:client`):** Exposes 8 read methods (`list_dashboards`, `get_dashboard`, `list_datasources`, `query_prometheus`, `list_alerts`, `list_alert_rules`, `list_annotations`, `list_silences`), 3 write methods (`create_annotation`, `create_silence`, `expire_silence`), zero-egress `verify_webhook_request`, and pure zero-policy `normalize_webhook_event`.
- **Agent capabilities & MCP presets (`kickside.grafana.traits`):**
  - `grafana_reader` and `preset.reader`: 8 read-only observability tools (`state.read`).
  - `grafana_responder` and `preset.responder`: 8 read tools + 2 approval-gated incident response actions (`grafana_create_annotation`, `grafana_create_silence`).
  - `grafana_operator` and `preset.operator`: full read access + all 3 approval-gated write tools including `grafana_expire_silence`.
- **Pullable Automation Sources (`kickside.grafana.source`):** Complete-pass `grafana_dashboards` and `grafana_alerts` sources plus incremental millisecond-watermark `grafana_annotations`; dashboards and annotations declare `reconcile.pull_keys`.
- **Writable Annotation Sink (`kickside.grafana.sink:grafana_annotation`):** `at_most_once` writable sink for posting Grafana deployment and incident annotations with strict `dest_ref` parity `noop` idempotency.
- **Built-in documentation (`kickside.grafana.docs`):** Publishes guides under `connectors/grafana/` covering setup, the security and trust boundary model, and observability sync and webhook integration.

## Security guarantees

- **Admin-only private configuration:** `base_url`, `service_account_token`, `webhook_secret`, `org_id`, `access_mode`, allowlists, and duration caps are read exclusively from admin-protected `private_context` and admin-writable `kickside.settings:settings`, never from user-writable `public_meta`.
- **Hardened HTTPS egress:** Outbound HTTP enforces strict HTTPS:443 origin pinning to the configured `base_url`, rejects IP literals (IPv4/IPv6/non-canonical), loopback/private/CGNAT/IMDS/local hosts, userinfo, traversal, and all 3xx redirects, verifies `reply.url` origin+path parity, caps responses at 10 MiB, suppresses all 5xx bodies, and redacts `glsa_...`, `glc_...`, `Bearer ...`, JWTs, and configured secrets. `http_client.private_ip` is explicitly denied in production security policies.
- **Secret and egress isolation:** `lifecycle.lua` (`get_status`, `delete`) and `webhook_normalize.lua` (`normalize_webhook_event`) carry zero secret or HTTP policies; `verify_webhook_request` carries secret and admin-settings policies only with zero outbound HTTP policies and zero `service` import.
- **Approval & confirmation gates:** All 3 write tools require `approval: { required: true, approve_all: true }`, `[state.read, state.write]`, component `ACCESS.WRITE`, `access_mode == "read_write"`, and explicit `confirm == true`.
