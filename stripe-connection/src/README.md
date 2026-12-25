<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# KickSide Stripe Connection

Connect one or more Stripe accounts to KickSide using a **restricted API key** (`rk_live_` or `rk_test_`) for read-only reporting, CRM/Dashboard data sources, and approval-gated billing operations.

> This provider (`kickside/stripe-connection`, namespace `kickside.stripe_connection`) is complementary to the standalone Storefront/Checkout/Webhook billing plugin (`kickside/stripe`, namespace `kickside.stripe`). Both can run side-by-side in the same workspace with zero namespace or route collision.

## Setup

1. In Stripe Dashboard, go to **Developers → API keys → Create restricted key**.
2. Grant **Read** access to the resources you want KickSide to inspect:
   - Customers
   - Subscriptions
   - Invoices
   - Charges
   - Balance transactions
   - Products & Prices
   - Core (`Account` read, used to verify connectivity and mode)
3. Only if you intend to enable the **Stripe Operator** trait, also grant **Write** access to:
   - Refunds (for `CreateStripeRefund`)
   - Subscriptions (for `CancelStripeSubscription`)
4. In KickSide, open **Connections → Add connection → Stripe**, paste the restricted key, and click **Connect**.

## Data Sources

All sources implement `kickside.data:pullable` and register as `kickside.automation.port` entries for Dashboards, Workflows, Automation, and CRM:

- `customers` — Stripe customers (`cus_*`)
- `subscriptions` — Subscriptions (`sub_*`)
- `invoices` — Invoices (`in_*`)
- `charges` — Charges (`ch_*`)
- `balance_transactions` — Balance transactions (`txn_*`)
- `products` — Catalog products (`prod_*`)
- `prices` — One-time and recurring prices (`price_*`)
- `revenue_summary` — Per-currency MRR, ARR, active/trialing counts, paid charges, refunded totals, and net revenue (currencies are **never** summed together)

## Agent Traits & MCP Presets

- **Stripe Reader** (`kickside.stripe_connection.traits:reader`, `state.read`, `meta.public: true`):
  - `ListStripeCustomers`
  - `GetStripeCustomer`
  - `ListStripeSubscriptions`
  - `ListStripeInvoices`
  - `ListStripeCharges`
  - `ListStripeBalanceTransactions`
  - `GetStripeRevenueSummary`
- **Stripe Operator** (`kickside.stripe_connection.traits:operator`, `state.read` + `state.write`, `meta.public: true`, `approval.required: true` for Inbox approvals):
  - `CreateStripeRefund`
  - `CancelStripeSubscription`

## Security Model

- Per-connection credentials are stored encrypted via `kickside/component` (`secret_fields: [api_key]`).
- All outbound calls strictly enforce `https://api.stripe.com` with **no** `http_client.private_ip` grant (`deny_private_http` + `deny_plain_http` attached to every HTTP-calling entry).
- Stripe keys (`sk_*`, `rk_*`, `whsec_*`) and secret-like fields are redacted from tool outputs and error messages.
- Operator actions enforce `ACCESS.WRITE` on the connection, require explicit `confirm: true` and an `idempotency_key`, and carry `approval: { required: true, approve_all: true }` so agents route mutations through Inbox approval.
