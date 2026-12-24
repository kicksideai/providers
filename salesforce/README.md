<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Salesforce

Connect Salesforce to KickSide so agents can inspect accounts, contacts, leads, opportunities, and custom objects under each connected user's own Salesforce permissions.

## Capabilities

This module provides the **Salesforce Reader** (`kickside.salesforce.traits:reader`) agent trait with four read-only tools:

- **`SalesforceDescribe`** (`describe_tool`): list visible Salesforce objects or inspect fields, labels, types, and picklist values on an object.
- **`SalesforceSearch`** (`search_tool`): search contacts, leads, and accounts by name, email, phone, or web domain.
- **`SalesforceList`** (`list_tool`): query records with typed filters, ordering, field selection, and cursor pagination.
- **`SalesforceGet`** (`get_tool`): read a single record with all visible fields and related names.

All tools enforce `state.read` MCP scope and use the connection selected in the trait configuration (`connection_id`). Unshared connections, missing actors, and foreign org origins fail closed.

## Setup

1. Configure your Salesforce My Domain address (e.g., `acme.my.salesforce.com`), OAuth Client ID, and Client Secret in **Settings → Salesforce**.
2. Use the callback URL displayed on the settings card when creating your Salesforce External Client App / Connected App.
3. Have each user connect their own Salesforce account via OAuth (PKCE S256 with `api`, `refresh_token`, and `openid` scopes).

## Security

- Connections are scoped per user and checked via `component.validate_access` on every tool call.
- Org instance URLs are validated strictly against `.my.salesforce.com` and `.my.salesforce.mil` suffixes.
- Data returned from Salesforce is treated as untrusted external content.

## Testing

```bash
make lint
make test
```

`make test` launches the local Salesforce API stand-in (`test-support/api-fake/salesforce/serve.mjs`) and runs all Wippy suites against it without external network access.
