<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Supabase Safety Model, Allowlists, and Write Guardrails

`kickside/supabase` is engineered with defense-in-depth controls so agents and automations can inspect and operate on Supabase projects without risking secret disclosure, cross-host SSRF, or accidental bulk mutations.

## Origin Pinning and Outbound Egress Controls

- Every outbound HTTP handler attaches six service-only security policies: `secret_context_dispatch`, `secret_context_read`, `provider_http_egress_policy`, `deny_private_http`, `deny_plain_http`, and `deny_metadata_http`.
- `provider_http_egress_policy` restricts outbound HTTPS exclusively to `https://<project_ref>.supabase.co(:443)?/(rest/v1/|storage/v1/|auth/v1/|functions/v1/)`.
- `url_guard` blocks cloud metadata hosts (including `169.254.169.254`, `100.100.100.200`, `fd00:ec2::254`, link-local `fe80::/10`, and NAT64/IPv4-mapped IPv6 variants), non-canonical numeric IPv4 literals, malformed RFC 4291 IPv6 addresses, trailing-dot hosts, embedded credentials, path traversal, and 3xx redirects.
- Lifecycle handlers (`get_status` and `delete`) delegate purely to `base_connection` with zero HTTP calls and zero secret or network policies.

## Least-Privilege Traits, Policies, and ACLs

- **Split tool policies:** `reader_tools`, `data_writer_tools`, and `operator_tools` are exact-ID `intent: tool_access` policies with zero `*` wildcards and zero shadowing from `module_access` or `module_runtime`.
- **Component ACL isolation:** Read operations require `ACCESS.READ`; write operations require `ACCESS.WRITE` AND `access_mode == "read_write"`. Unknown or inaccessible connections are hidden as `NOT_FOUND` to prevent enumeration.
- **Read-only default:** New connections default to `read_only`, refusing all mutations server-side even if a caller holds write tool access.

## Table, RPC, and Bucket Allowlists

- Configuring `allowed_tables` restricts `list_tables`, `select_rows` (including every PostgREST embedded resource join in `select`), `call_rpc_readonly`, `insert_rows`, `update_rows`, `delete_rows`, `call_rpc`, the pullable `supabase_table_rows` source, and the writable `supabase_table` sink to the listed `(schema, name)` pairs. Unqualified names bind strictly to `default_schema`; cross-schema access requires explicit `schema.table` entries.
- Configuring `allowed_buckets` restricts `list_buckets`, `list_objects`, `create_signed_url`, and `delete_objects` to the listed bucket IDs.
- Both allowlists fail closed if configured with invalid syntax or non-string values.

## Mutation Guardrails and Data Hygiene

- **Human approval:** All six write tools declare `approval: { required: true, approve_all: true }` and require both `state.read` and `state.write` MCP scopes.
- **No accidental full-table updates or deletes:** `supabase_update_rows` and `supabase_delete_rows` reject empty or missing `filters` at both schema and service layers, validate every PostgREST operator to block filter injection, and require explicit `confirm: true`.
- **Explicit confirmation:** `supabase_call_rpc`, `supabase_invoke_edge_function`, and `supabase_delete_objects` also require `confirm: true`.
- **Bounded operations:** `select_rows` caps `limit` at 200; `create_signed_url` bounds `expires_in` to `1..86400` seconds and rejects traversal paths; `invoke_edge_function` validates function slugs, prevents overriding `Authorization` / `apikey` / `Host` headers, and bounds text responses.
- **Sensitive field stripping and redaction:** `list_auth_users` projects only safe non-secret user attributes, stripping `encrypted_password`, confirmation/recovery/email-change tokens, and sensitive metadata keys. Transport errors redact `api_key`, `apikey`, `Authorization: Bearer`, JWT-shaped tokens, and raw 5xx bodies completely.
