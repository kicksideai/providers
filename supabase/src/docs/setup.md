<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Supabase Setup and Project Credentials

Connect a Supabase project to KickSide using the project reference and an API key. All requests target `https://<project_ref>.supabase.co` over HTTPS port 443 across PostgREST (`/rest/v1/`), Storage (`/storage/v1/`), Auth Admin (`/auth/v1/admin/`), and Edge Functions (`/functions/v1/`).

## Prerequisites

1. Open your project in the Supabase Dashboard and navigate to **Project Settings → API**.
2. Copy the **Project Reference** (`project_ref`), which is the lowercase subdomain in `https://<project_ref>.supabase.co`.
3. Choose the narrowest API key for your use case:
   - **Publishable / anon key** for Row-Level Security (RLS) scoped reads and low-privilege agent queries.
   - **Secret / service_role key** for server-side automation syncs, writable sinks, Storage bucket administration, and Auth Admin user listings.

## Connection Fields

- **Project reference (`project_ref`, required):** Strict lowercase alphanumeric and hyphen identifier (`^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$`). Pins all outbound requests to `https://<project_ref>.supabase.co`.
- **Supabase API key (`api_key`, required, secret):** Encrypted in private component context (`read_access: admin`). Sent strictly in `apikey` and `Authorization: Bearer` headers and never returned to callers.
- **Default PostgreSQL schema (`default_schema`, default `public`):** Valid SQL identifier (`^[A-Za-z_][A-Za-z0-9_]*$`). When set to a non-default schema, KickSide sends `Accept-Profile` on reads and `Content-Profile` / `Accept-Profile` on writes.
- **Access mode (`access_mode`, default `read_only`):** Keep `read_only` for inspection, reporting, and pullable table sources. Switch to `read_write` only when agents or automations need row writes, mutating RPCs, Edge Functions, Storage deletions, or writable table sinks.
- **Allowed tables / views / RPCs (`allowed_tables`, optional):** Comma-separated list of PostgREST table, view, and RPC names. Unqualified entries (for example, `orders`) bind strictly to `default_schema`; use explicit `schema.table` entries (for example, `analytics.events`) to permit resources in additional schemas. Enforced across every PostgREST read, embedded resource join, write, RPC invocation, pullable source, and writable sink.
- **Allowed Storage buckets (`allowed_buckets`, optional):** Comma-separated list of Storage bucket IDs. Enforced across bucket listings, object listings, signed URL generation, and object deletions.
- **Request timeout (`timeout_seconds`, optional, default `15`):** Integer string between `5` and `120` seconds.

## Verifying Connectivity and Discovery

- **Test Connection (`test_connection`)** calls `GET /rest/v1/` to validate `project_ref` and `api_key`, reporting the resolved origin, active schema, and counts of exposed tables and RPC functions.
- **Resource Discovery (`discover_resources`)** enumerates exposed PostgREST tables/views (`supabase_table`) and Storage buckets (`supabase_bucket`) with optional `type`, `q`, `limit`, and lossless cursor pagination. If an anon or restricted key lacks Storage bucket listing permissions (HTTP 403), combined discovery degrades gracefully and still returns allowed PostgREST tables.
