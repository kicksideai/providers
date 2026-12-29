<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/supabase

Connect Supabase projects to KickSide via PostgREST (`/rest/v1/`), Storage (`/storage/v1/`), Auth Admin (`/auth/v1/admin/`), and Edge Functions (`/functions/v1/`) on `https://<project_ref>.supabase.co`.

## What this module provides

- **Connection (`kickside.supabase.connection:connection`)** — Credential-backed Data connection with strict `project_ref` origin pinning, encrypted `api_key`, configurable `default_schema`, `read_only` default mode, optional `allowed_tables` and `allowed_buckets` allowlists, OpenAPI-backed `test_connection` (`GET /rest/v1/`), and lossless paginated `discover_resources` across PostgREST tables/views and Storage buckets.
- **Typed Client Contract (`kickside.supabase:client`)** — 7 read operations (`list_tables`, `select_rows`, `call_rpc_readonly`, `list_buckets`, `list_objects`, `create_signed_url`, `list_auth_users`) and 6 write operations (`insert_rows`, `update_rows`, `delete_rows`, `call_rpc`, `invoke_edge_function`, `delete_objects`).
- **Agent Traits & MCP Presets (`kickside.supabase.traits`)** — `supabase_reader`, `supabase_data_writer`, and `supabase_operator` traits plus `preset.reader`, `preset.data_writer`, and `preset.operator` MCP presets, with `approval.required: true` on every mutating tool, non-empty `filters` on row updates/deletes, and explicit `confirm: true` guardrails.
- **Pullable Table Source (`kickside.supabase.source`)** — `kickside.data:pullable` source and `kickside.automation.port` (`supabase_table_rows`) with composite `(updated_at, id)` keyset pagination, strict RFC3339 `backfill_since`, exact 64-bit integer ID preservation, and immutable `id`-ordered `reconcile.pull_keys`.
- **Writable Table Sink (`kickside.supabase.sink`)** — `kickside.data:writable` sink and `kickside.automation.port` (`supabase_table`) supporting idempotent PostgREST upserts (`on_conflict`) and single-row deletes with `at_least_once` delivery and `allowed_tables` enforcement.
- **Documentation (`kickside.supabase.docs`)** — Embedded `wippy.documentation.page` guides for setup, safety model, and data sync workflows.

## Registry namespaces

- `kickside.supabase` — `ns.definition`, dependencies, `endpoint_api` requirement, and `kickside.supabase:client` contract.
- `kickside.supabase.client` — `url_guard`, `api`, and `service`.
- `kickside.supabase.connection` — `connection` contract binding, pure `lifecycle` (`get_status`, `delete`), and typed client handlers.
- `kickside.supabase.traits` — 13 tools, 3 agent traits, and 3 MCP presets.
- `kickside.supabase.source` — `supabase_table_rows` pullable source, reconcile key scanner, and automation port.
- `kickside.supabase.sink` — `supabase_table` writable sink and automation port.
- `kickside.supabase.docs` — Embedded operational guides.
- `kickside.supabase.security` — Exact-ID `module_access`, `module_runtime`, split `reader_tools` / `data_writer_tools` / `operator_tools` (`intent: tool_access`), `provider_http_egress_policy`, `secret_context_dispatch`, `secret_context_read`, `deny_private_http`, `deny_plain_http`, and `deny_metadata_http`.
