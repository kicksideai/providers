<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Supabase Table Sync, Writable Sinks, and Agent Workflows

Use `kickside/supabase` to stream rows out of PostgreSQL tables via PostgREST, sync records back idempotently, and give agents safe operational tools.

## Pullable Source: `supabase_table_rows`

The `kickside.supabase.source:supabase_table_rows` automation port implements `kickside.data:pullable` with `reconcile.pull_keys`:

- **Configuration:** Select a Supabase `connection_id`, target `table` (must satisfy `allowed_tables`), optional `schema`, `id_column` (default `id`), `updated_at_column` (default `updated_at`), optional `select` projection, and optional strict RFC3339 `backfill_since`.
- **Stable composite keyset pagination:** Pages are ordered by `<updated_at_column>.asc,<id_column>.asc` and resumed with a PostgREST composite predicate `or=(<updated_at>.gt.<cursor_upd>,and(<updated_at>.eq.<cursor_upd>,<id>.gt.<cursor_id>))`. Concurrent updates to earlier rows never shift page boundaries, and rows sharing the same timestamp are never skipped or duplicated.
- **Exact 64-bit integer IDs:** Bigint primary keys are converted via `math.tointeger` to exact decimal strings without float64 precision loss.
- **Reconciliation (`pull_table_rows_keys`):** Enumerates live row keys in immutable `<id_column>.asc` order using `<id_column>=gt.<last_id>` keyset cursors and applies the same `backfill_since` filter for full parity with `pull_table_rows`.

## Writable Sink: `supabase_table`

The `kickside.supabase.sink:supabase_table` automation port implements `kickside.data:writable` (`delivery: at_least_once`, `input_shape: record`):

- **Idempotent upserts (`sink_op: "upsert"`):** Sends `POST /rest/v1/<table>?on_conflict=<id_column>` with `Prefer: resolution=merge-duplicates,return=representation`. Re-delivering the same record updates the same row cleanly instead of creating duplicates. When `identity_key` is supplied and the record omits `id_column`, the sink writes `identity_key` into `id_column`.
- **Single-row deletes (`sink_op: "delete"`):** Sends `DELETE /rest/v1/<table>?<id_column>=eq.<id>` using `dest_ref.id`, `input.<id_column>`, or `identity_key`. Deleting an already-absent row succeeds idempotently with `result: "deleted"`.
- **Error classification:** Connection or endpoint misconfiguration fails with `code: "invalid_config"` (`scope: "connection"` or `"flow"`), while malformed row payloads fail with `code: "invalid_request"` (`scope: "item"`) so bad records never mask broken credentials.

## Recommended Agent Workflows

1. **Read-only data investigation (`supabase_reader`):** Call `supabase_list_tables` to inspect table columns and RPC signatures, then call `supabase_select_rows` with targeted `filters` and `order`, or `supabase_call_rpc_readonly` for read-only analytical functions.
2. **Scoped data updates (`supabase_data_writer`):** Always query target rows first with `supabase_select_rows`, verify the exact filter matches only intended rows, and propose `supabase_update_rows` or `supabase_delete_rows` with explicit `filters` and `confirm: true` for human approval.
3. **Full project operations (`supabase_operator`):** Combine database reads/writes with Storage inspection (`supabase_list_buckets`, `supabase_list_objects`, `supabase_create_signed_url`), approval-gated `supabase_delete_objects`, and `supabase_invoke_edge_function`.
