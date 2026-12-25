<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/teams

Microsoft Teams Bot Framework channel connection provider for KickSide: Entra ID client-credentials OAuth (`login.microsoftonline.com`), inbound DM and channel `@mention` webhook (`POST /public/teams/webhook`), `reply_provider` delivery, and approval-gated agent tools.

This module installs independently into a [KickSide](https://kickside.ai) host.

## Quick start

1. Register an **Azure Bot** / **Microsoft Entra ID** application with a client secret and enable the **Microsoft Teams** channel.
2. Point the bot messaging endpoint to `<your-host>/api/public/teams/webhook` (or the configured `public_router` prefix + `/teams/webhook`).
3. In **Connections → Microsoft Teams**, enter:
   - **Tenant ID** (`tenant_id`): Entra ID tenant UUID (or `botframework.com` for multi-tenant Bot Framework OAuth).
   - **App ID** (`app_id`): Azure Bot / Entra application (client) ID.
   - **App secret** (`app_secret`): Stored encrypted in private component context; never returned to callers.
   - **Default service URL** (`service_url`): Regional Bot Framework endpoint (for example `https://smba.trafficmanager.net/amer/`).
   - **Allowed tenant IDs** (`allowed_tenants`, optional): Comma-separated Entra tenant IDs allowed to invoke the webhook.
   - **Webhook secret** (`webhook_secret`, optional): Shared secret required on inbound webhook calls when terminating behind a trusted proxy or gateway.

## Agent capabilities and MCP presets

| Capability / Preset | Tools | Scopes | Approval |
| --- | --- | --- | --- |
| **Teams Reader** (`teams_reader`) | `TeamsListConversations`, `TeamsRead` | `state.read` | Read-only |
| **Teams Operator** (`teams_operator`) | `TeamsListConversations`, `TeamsRead`, `TeamsSendMessage` | `state.read`, `state.write` | `approval.required: true` on `TeamsSendMessage` |

## Security guarantees

- **Strict HTTPS allowlist (SSRF protection):** Both function-scoped runtime policies (`http_client.private_ip` deny + `http://` deny) and `url_guard` restrict outbound calls exclusively to port `443` HTTPS on approved Microsoft origins (`*.botframework.com`, `*.trafficmanager.net`, `login.microsoftonline.com`). Loopback, RFC1918, metadata (`169.254.169.254`), IPv6 literals, `.local`/`.internal`, and path traversal are rejected.
- **Webhook validation & idempotency:** Inbound activities require an authenticated bearer token (Bot Framework JWT claim validation for `iss`/`aud`/`exp`/`nbf`/`serviceUrl`/tenant allowlist, plus constant-time `webhook_secret` verification when configured). Duplicate activity IDs are ignored cleanly.
- **Zero secret leakage:** App secrets and bearer access tokens are redacted from every error message and never returned to tools or logs.
- **Production note:** Terminate public Bot Framework traffic behind Microsoft OpenID JWKS signature verification (or your gateway's signed `webhook_secret` header) before forwarding to `/teams/webhook`.

## Development

```sh
make -C teams lockrefresh
make -C teams lint test
make -C teams test-pg
```

### Instance endpoints

| Requirement | Default |
| --- | --- |
| [`kickside.teams:endpoint_api`](src/_index.yaml) | `https://smba.trafficmanager.net/amer` |
| [`kickside.teams:endpoint_token`](src/_index.yaml) | `https://login.microsoftonline.com` |

See [src/README.md](src/README.md) for registry entries, contracts, and security policies.
