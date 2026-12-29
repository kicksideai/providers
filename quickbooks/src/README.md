<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/quickbooks

Connect QuickBooks Online companies to KickSide via the Intuit Accounting API v3 (`https://quickbooks.api.intuit.com/v3/company/<realm_id>/` and Sandbox) with canonical `kickside/oauth` persisted OAuth 2.0 token storage and refresh-token rotation.

## What this module provides

- **Intuit OAuth 2.0 Provider (`kickside.quickbooks.oauth:provider`)** — Integrates `kickside.oauth:oauth_connection` and `kickside.oauth:base_connector` (`client_secret_basic`, form body, `com.intuit.quickbooks.accounting`) with admin settings (`kickside.quickbooks.oauth:settings_block`) for `realm_id`, `environment`, `minor_version`, `access_mode`, `max_invoice_amount`, and `timeout_seconds`.
- **Access-Token Connection (`kickside.quickbooks.connection:connection`)** — Credential-backed Finance connection for sandboxes or externally managed Bearer tokens, with CompanyInfo-backed `test_connection` and QBO-paginated `discover_resources` over Chart of Accounts and Customers.
- **Typed Client Contract (`kickside.quickbooks:client`)** — 10 read operations (`get_company_info`, `list_customers`, `get_customer`, `list_invoices`, `get_invoice`, `list_payments`, `list_bills`, `list_accounts`, `list_items`, `get_report`) and 6 write operations (`create_customer`, `update_customer`, `create_invoice`, `send_invoice`, `record_payment`, `void_invoice`).
- **Agent Traits & MCP Presets (`kickside.quickbooks.traits`)** — `quickbooks_reader`, `quickbooks_bookkeeper`, and `quickbooks_operator` traits plus `preset.reader`, `preset.bookkeeper`, and `preset.operator` MCP presets, with `approval.required: true` and `confirm: true` on every write tool.
- **4 Pullable Accounting Sources (`kickside.quickbooks.source`)** — `qbo_invoices`, `qbo_customers`, `qbo_payments`, and `qbo_bills` implementing `kickside.data:pullable` with composite `(MetaData.LastUpdatedTime, Id, SyncToken)` ordering, `SyncToken`-aware UTC RFC3339NANO `source_version`, and `Id`-ordered `reconcile.pull_keys`.
- **Writable Customer Sink (`kickside.quickbooks.sink`)** — `qbo_customer` implementing `kickside.data:writable` with `at_least_once` idempotent customer lookup-and-upsert (including inactive customers) and fail-closed `SyncToken` concurrency.
- **Documentation (`kickside.quickbooks.docs`)** — Embedded `wippy.documentation.page` guides for setup, safety model, and accounting sync & reconciliation.

## Registry namespaces

- `kickside.quickbooks` — `ns.definition`, dependencies, `env_storage` requirement, and `kickside.quickbooks:client` contract.
- `kickside.quickbooks.oauth` — Intuit OAuth 2.0 provider descriptor, admin-validated settings definitions, settings validators (`validate_realm_id`, `validate_environment`, `validate_minor_version`, `validate_access_mode`, `validate_max_invoice_amount`, `validate_timeout_seconds`), and `settings_block`.
- `kickside.quickbooks.client` — `url_guard`, `qbo_query`, `api`, and `service`.
- `kickside.quickbooks.connection` — Access-token `connection` contract binding, pure `lifecycle` (`get_status`, `delete`), and typed client handlers.
- `kickside.quickbooks.traits` — 16 tools, 3 agent traits, and 3 MCP presets.
- `kickside.quickbooks.source` — 4 pullable accounting sources, 4 reconcile key scanners, and 4 automation ports.
- `kickside.quickbooks.sink` — `qbo_customer` writable sink and automation port.
- `kickside.quickbooks.docs` — Embedded operational guides.
- `kickside.quickbooks.security` — Exact-ID `module_access`, `module_runtime`, split `reader_tools` / `bookkeeper_tools` / `operator_tools` (`intent: tool_access`), `provider_http_egress_policy`, `secret_context_dispatch`, `secret_context_read`, `component_oauth_read`, `settings_read`, `deny_private_http`, `deny_plain_http`, and `deny_metadata_http`.
