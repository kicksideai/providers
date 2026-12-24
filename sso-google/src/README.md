<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# kickside/sso-google

Google OIDC login provider for the KickSide SSO framework.

This module installs independently into a [KickSide](https://kickside.ai) host.

## Quick start

In **System → Modules**, select the package from the Wippy Hub and review its
requirements. For CLI dependency setup, run from the host application directory:

```sh
wippy add kickside/sso-google
wippy install
```

Apply host bindings and migrations through the application install plan.
Configure the Google OIDC client and callback URI, then enable the provider in SSO settings.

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

1. In [Google Cloud credentials](https://console.cloud.google.com/apis/credentials),
   create an OAuth client ID of type **Web application**.
2. Add an authorized redirect URI:
   `https://<your KickSide address>/api/public/sso/google/callback`
3. Copy the client ID and the client secret.
4. In KickSide, open **System → Settings → SSO**, enter both,
   turn the provider on and save.

### Settings

| Setting | Type |
| --- | --- |
| [`kickside.sso.providers.google/enabled`](https://github.com/kicksideai/providers/blob/main/sso-google/src/_index.yaml) | `bool` |
| [`kickside.sso.providers.google/client_id`](https://github.com/kicksideai/providers/blob/main/sso-google/src/_index.yaml) | `string` |
| [`kickside.sso.providers.google/client_secret`](https://github.com/kicksideai/providers/blob/main/sso-google/src/_index.yaml) | `secret` |
| [`kickside.sso.providers.google/scopes`](https://github.com/kicksideai/providers/blob/main/sso-google/src/_index.yaml) | `json` |

## Links

- [KickSide](https://kickside.ai)
- [Module authoring](https://github.com/kicksideai/docs/blob/main/building-modules/index.md)
- [Wippy documentation](https://wippy.ai)
- [Wippy Hub](https://hub.wippy.ai/kickside/sso-google)

## License

[KickSide Community License 1.0](https://github.com/kicksideai/providers/blob/main/sso-google/LICENSE). Vendored dependencies retain their own licenses.

### Host requirements

Bind these exact requirement IDs through the module’s dependency declaration
or Hub plan. Existing explicit bindings take precedence over defaults.

| Requirement | Declared default |
| --- | --- |
| [`kickside.sso.providers.google:endpoint_issuer`](https://github.com/kicksideai/providers/blob/main/sso-google/src/_index.yaml) | `https://accounts.google.com` |
| [`kickside.sso.providers.google:endpoint_authorize`](https://github.com/kicksideai/providers/blob/main/sso-google/src/_index.yaml) | `https://accounts.google.com/o/oauth2/v2/auth` |
| [`kickside.sso.providers.google:endpoint_token`](https://github.com/kicksideai/providers/blob/main/sso-google/src/_index.yaml) | `https://oauth2.googleapis.com/token` |
| [`kickside.sso.providers.google:endpoint_userinfo`](https://github.com/kicksideai/providers/blob/main/sso-google/src/_index.yaml) | `https://openidconnect.googleapis.com/v1/userinfo` |
| [`kickside.sso.providers.google:endpoint_jwks`](https://github.com/kicksideai/providers/blob/main/sso-google/src/_index.yaml) | `https://www.googleapis.com/oauth2/v3/certs` |
