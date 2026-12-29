<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/supabase

Supabase project connector for KickSide targeting **PostgREST** (`/rest/v1/`), **Storage** (`/storage/v1/`), **Auth Admin** (`/auth/v1/admin/`), and **Edge Functions** (`/functions/v1/`) on `https://<project_ref>.supabase.co`.

This module installs independently into a [KickSide](https://kickside.ai) host and provides:

- **Typed Service Contract (`kickside.supabase:client`)** — 7 read operations and 6 write operations gated by `ACCESS.WRITE`, `access_mode == "read_write"`, optional `allowed_tables` and `allowed_buckets` allowlists, and mandatory non-empty filters on row updates and deletes without ever exposing the raw API key.
- **Agent Capabilities & MCP Presets** — `supabase_reader`, `supabase_data_writer`, and `supabase_operator` traits plus `preset.reader`, `preset.data_writer`, and `preset.operator` MCP presets.
- **Pullable Automation Source (`kickside.data:pullable`)** — `supabase_table_rows` streams rows from any allowed PostgREST table with composite keyset pagination `(updated_at, id)`, strict RFC3339 `backfill_since`, exact 64-bit integer ID preservation, and immutable `id`-ordered `reconcile.pull_keys`.
- **Writable Automation Sink (`kickside.data:writable`)** — `supabase_table` performs idempotent PostgREST upserts (`resolution=merge-duplicates`) and single-row deletes with `at_least_once` delivery semantics and `allowed_tables` enforcement.
- **Embedded Documentation** — `wippy.documentation.page` guides for setup, safety model, and data sync workflows.

## Quick start

1. Locate your Supabase project reference (`project_ref`, the subdomain in `https://<project_ref>.supabase.co`) and generate an API key in **Project Settings → API** (publishable/anon key for RLS-scoped reads, or secret/service_role key for server-side administration and syncs).
2. In **Connections → Supabase**, configure:
   - **Project reference** (`project_ref`): Lowercase alphanumeric/hyphen project ref (`^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$`) pinning outbound HTTPS strictly to `https://<project_ref>.supabase.co`.
   - **API key** (`api_key`): Stored encrypted in private component context and sent strictly as `apikey` and `Authorization: Bearer` headers; never returned to callers.
   - **Default schema** (`default_schema`): PostgreSQL schema name (default `public`, sent via `Accept-Profile` / `Content-Profile` when non-default).
   - **Access mode** (`access_mode`): `read_only` (default, recommended) or `read_write` (permits approval-gated writes, RPC mutations, Edge Functions, storage object deletes, and writable table sink writes).
   - **Allowed tables / RPCs** (`allowed_tables`): Optional comma-separated allowlist restricting all PostgREST table reads, writes, RPC invocations, pullable source reads, and writable sink writes.
   - **Allowed storage buckets** (`allowed_buckets`): Optional comma-separated allowlist restricting all Storage bucket and object reads and deletes.
   - **Advanced**:
     - `timeout_seconds`: HTTP request timeout in seconds (`5`–`120`, default `15`).

## Agent capabilities and MCP presets

- **Supabase Reader (`supabase_reader` / `preset.reader`)**: `supabase_list_tables`, `supabase_select_rows`, `supabase_call_rpc_readonly`, `supabase_list_buckets`, `supabase_list_objects`, `supabase_create_signed_url`, `supabase_list_auth_users` (`state.read`, read-only).
- **Supabase Data Writer (`supabase_data_writer` / `preset.data_writer`)**: All 7 read tools plus `supabase_insert_rows`, `supabase_update_rows`, `supabase_delete_rows`, and `supabase_call_rpc` (`state.read`, `state.write`; `approval.required: true` on all writes; non-empty `filters` + `confirm: true` on update/delete; `confirm: true` on RPC).
- **Supabase Operator (`supabase_operator` / `preset.operator`)**: Full superset of all 7 read tools and all 6 write tools, adding `supabase_invoke_edge_function` and `supabase_delete_objects` (`approval.required: true` and `confirm: true`).

## Security guarantees

- **Strict HTTPS:443 origin & path pinning:** Outbound HTTP functions enforce `provider_http_egress_policy` (`^https://[a-z0-9][a-z0-9-]{1,61}[a-z0-9]\.supabase\.co(:443)?/(rest/v1/|storage/v1/|auth/v1/|functions/v1/)`), `deny_private_http`, `deny_plain_http`, and `deny_metadata_http`. `url_guard` blocks metadata hosts, non-canonical numeric IPv4, malformed/private RFC 4291 IPv6, trailing-dot domains, redirects, path traversal, and PostgREST filter injection.
- **Secret, JWT & 5xx redaction:** API keys, `apikey`/`Authorization: Bearer` headers, JWT-shaped tokens, and raw upstream 5xx bodies are redacted before returning errors. Auth Admin user listing strips password hashes and verification tokens via strict allowlist projection.
- **Least-privilege exact-ID policies:** `module_access`, `module_runtime`, `reader_tools`, `data_writer_tools`, and `operator_tools` enumerate every entry ID explicitly with zero `*` wildcards and zero tool shadowing.
- **No accidental full-table mutations:** `supabase_update_rows` and `supabase_delete_rows` unconditionally require non-empty validated `filters` plus `confirm: true`, `ACCESS.WRITE`, `access_mode == "read_write"`, and `allowed_tables` compliance.

## Development

```sh
make -C supabase lockrefresh
make -C supabase lint test
make -C supabase test-pg
```

See [src/README.md](src/README.md) for registry namespaces, contracts, automation ports, and security policies.
