<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# kickside/sso-github

GitHub OAuth login provider for the KickSide SSO framework.

This module installs independently into a [KickSide](https://kickside.ai) host.

## Quick start

In **System → Modules**, select the package from the Wippy Hub and review its
requirements. For CLI dependency setup, run from the host application directory:

```sh
wippy add kickside/sso-github
wippy install
```

Apply host bindings and migrations through the application install plan.
Configure the GitHub OAuth client and callback URI, then enable the provider in SSO settings.

## Requirements

Wippy 0.3.x; repository validation uses the latest stable Wippy release. Use current Hub dependencies
for the contracts declared by the module.
The standalone harness uses SQLite and declares a PostgreSQL test profile.
Development uses Make and the Wippy CLI.

## Development

From this module directory:

```sh
make lockrefresh
make lint
make test
(cd test && wippy test --profile postgres --set vars.pg_database=kickside_readme_test)
```

Create a dedicated PostgreSQL database before the profile run and drop it
afterward. Set the `pg_host`, `pg_port`, `pg_username`, and `pg_password`
variables in the harness configuration for your test server.

## Provider configuration

Install with `kickside/sso`. SSO login is separate from a service OAuth connection.

### Set up

1. In GitHub, open [OAuth apps](https://github.com/settings/developers) under the
   developer settings and register a new app.
2. Set the authorization callback URL:
   `https://<your KickSide address>/api/public/sso/github/callback`
3. Copy the client ID, and create and copy a client secret.
4. In KickSide, open **System → Settings → SSO**, enter both,
   turn the provider on and save.

### Settings

| Setting | Type |
| --- | --- |
| [`kickside.sso.providers.github/enabled`](https://github.com/kicksideai/providers/blob/main/sso-github/src/_index.yaml) | `bool` |
| [`kickside.sso.providers.github/client_id`](https://github.com/kicksideai/providers/blob/main/sso-github/src/_index.yaml) | `string` |
| [`kickside.sso.providers.github/client_secret`](https://github.com/kicksideai/providers/blob/main/sso-github/src/_index.yaml) | `secret` |
| [`kickside.sso.providers.github/scopes`](https://github.com/kicksideai/providers/blob/main/sso-github/src/_index.yaml) | `json` |

## Links

- [KickSide](https://kickside.ai)
- [Module authoring](https://github.com/kicksideai/docs/blob/main/building-modules/index.md)
- [Wippy documentation](https://wippy.ai)
- [Wippy Hub](https://hub.wippy.ai/kickside/sso-github)

## License

[KickSide Community License 1.0](https://github.com/kicksideai/providers/blob/main/sso-github/LICENSE). Vendored dependencies retain their own licenses.

### Host requirements

Bind these exact requirement IDs through the module’s dependency declaration
or Hub plan. Existing explicit bindings take precedence over defaults.

| Requirement | Declared default |
| --- | --- |
| [`kickside.sso.providers.github:endpoint_authorize`](https://github.com/kicksideai/providers/blob/main/sso-github/src/_index.yaml) | `https://github.com/login/oauth/authorize` |
| [`kickside.sso.providers.github:endpoint_token`](https://github.com/kicksideai/providers/blob/main/sso-github/src/_index.yaml) | `https://github.com/login/oauth/access_token` |
| [`kickside.sso.providers.github:endpoint_userinfo`](https://github.com/kicksideai/providers/blob/main/sso-github/src/_index.yaml) | `https://api.github.com/user` |
| [`kickside.sso.providers.github:endpoint_emails`](https://github.com/kicksideai/providers/blob/main/sso-github/src/_index.yaml) | `https://api.github.com/user/emails` |
