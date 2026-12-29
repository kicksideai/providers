<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/quickbooks

QuickBooks Online Accounting API v3 connector for KickSide targeting `https://quickbooks.api.intuit.com/v3/company/<realm_id>/...` (and `https://sandbox-quickbooks.api.intuit.com` for Sandbox), integrated with canonical `kickside/oauth` for persisted 60-minute access tokens, rotating refresh tokens, and `needs_reauth` lifecycle handling.

This module installs independently into a [KickSide](https://kickside.ai) host and provides:

- **Canonical Intuit OAuth 2.0 Integration (`kickside.quickbooks.oauth:provider`)** — Uses `kickside.oauth:oauth_connection` and `kickside.oauth:base_connector` (`client_secret_basic`, form body, `com.intuit.quickbooks.accounting`) so KickSide persists OAuth2 tokens, rotates refresh tokens atomically with generation guards, and surfaces `needs_reauth` on revocation. A manual access-token binding (`kickside.quickbooks.connection:connection`) is also available for sandboxes and externally managed tokens.
- **Typed Service Contract (`kickside.quickbooks:client`)** — 10 read operations and 6 write operations gated by `ACCESS.WRITE`, `access_mode == "read_write"`, explicit `confirm == true`, `SyncToken` optimistic concurrency, and optional `max_invoice_amount` write caps without ever exposing raw OAuth credentials.
- **Injection-Safe QBO Query Builder (`kickside.quickbooks.client:qbo_query`)** — Builds valid QuickBooks v3 Query Language statements strictly from allowlisted entities, top-level-only `SELECT` projections (rejecting dotted `SELECT` fields that trigger Fault `4000`), typed per-entity filter allowlists, second-precision `WHERE` timestamps, calendar-validated dates, decimal-safe numbers, and bounded `STARTPOSITION`/`MAXRESULTS`.
- **Agent Capabilities & MCP Presets** — `quickbooks_reader`, `quickbooks_bookkeeper`, and `quickbooks_operator` traits plus `preset.reader`, `preset.bookkeeper`, and `preset.operator` MCP presets.
- **4 Pullable Accounting Sources (`kickside.data:pullable`)** — `qbo_invoices`, `qbo_customers`, `qbo_payments`, and `qbo_bills` with incremental `(MetaData.LastUpdatedTime, Id, SyncToken)` composite ordering, `SyncToken`-aware fixed-width UTC RFC3339NANO `source_version`, and `Id`-ordered `reconcile.pull_keys`.
- **Writable Customer Sink (`kickside.data:writable`)** — `qbo_customer` performs idempotent customer lookup-and-upsert (including inactive customers via `Active IN (true, false)`) with fail-closed `SyncToken` concurrency and `at_least_once` delivery semantics.
- **Embedded Documentation** — `wippy.documentation.page` guides for setup, safety model, and accounting sync & reconciliation.

## Quick start

1. In **Settings → QuickBooks Online**, configure your Intuit OAuth 2.0 **Client ID**, **Client Secret**, **Company ID (Realm ID)**, **Environment** (`production` or `sandbox`), **Access mode** (`read_only` default or `read_write`), and optional **Max Write Amount Cap** (`max_invoice_amount`).
2. In **Connections → QuickBooks Online**, authorize your company via OAuth 2.0 (recommended for production so 60-minute access tokens and rotating refresh tokens persist automatically). For quick sandbox testing with an externally minted token, you can also use **QuickBooks Online (access token)**.

## Development

```sh
make -C quickbooks lockrefresh
make -C quickbooks lint test
make -C quickbooks test-pg
```

See [src/README.md](src/README.md) for registry namespaces, contracts, automation ports, and security policies.
