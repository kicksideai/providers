<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# KickSide Salesforce

Connects a person to their Salesforce org and gives agents a read capability.

## Set up

Settings, Integrations, Salesforce shows the steps. An administrator creates an External
Client App in the org, then saves the org's My Domain address, the consumer key
and the consumer secret. The environment variables `SALESFORCE_ORG_ADDRESS`,
`SALESFORCE_CLIENT_ID` and `SALESFORCE_CLIENT_SECRET` serve as defaults.

Salesforce gives API access in Enterprise, Performance, Unlimited and Developer
Edition, and in Professional Edition with the API add-on. Each person needs the
permission API Enabled.

## Use

Add the Salesforce Reader capability to an agent and choose a connection.

| Tool | Does |
|---|---|
| `SalesforceDescribe` | objects and fields the person may see |
| `SalesforceSearch` | contacts, leads and accounts by name, e-mail, phone or domain |
| `SalesforceList` | records of one object by filter, ordered and paged |
| `SalesforceGet` | one record with owner and related names |

Salesforce applies the connected person's sharing and field permissions.

## Test

`make test-stand-in` checks the Salesforce stand-in in `test-support/api-fake`.
`make test` runs the harness against it; the org host names in
`test-support/api-fake/salesforce/index.mjs` resolve to loopback there, and port
443 is free.
