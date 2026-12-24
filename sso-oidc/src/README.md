<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# kickside/sso-oidc

Configurable generic OIDC login provider.

This module installs independently into a [KickSide](https://kickside.ai) host.

## Quick start

In **System → Modules**, select the package from the Wippy Hub and review its
requirements. For CLI dependency setup, run from the host application directory:

```sh
wippy add kickside/sso-oidc
wippy install
```

Apply host bindings and migrations through the application install plan.
Configure issuer, client credentials, callback URI, and claim mapping, then enable the provider in SSO settings.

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

1. Register a web app (confidential client) with your sign-in provider.
2. Set its redirect URI:
   `https://<your KickSide address>/api/public/sso/oidc/callback`
3. Copy the client ID, the client secret and the issuer URL. KickSide reads the
   endpoints from `/.well-known/openid-configuration` under the issuer.
4. In KickSide, open **System → Settings → SSO**, enter these three,
   turn the provider on and save.

### Settings

| Setting | Type |
| --- | --- |
| [`kickside.sso.providers.oidc/enabled`](https://github.com/kicksideai/providers/blob/main/sso-oidc/src/_index.yaml) | `bool` |
| [`kickside.sso.providers.oidc/issuer`](https://github.com/kicksideai/providers/blob/main/sso-oidc/src/_index.yaml) | `string` |
| [`kickside.sso.providers.oidc/client_id`](https://github.com/kicksideai/providers/blob/main/sso-oidc/src/_index.yaml) | `string` |
| [`kickside.sso.providers.oidc/client_secret`](https://github.com/kicksideai/providers/blob/main/sso-oidc/src/_index.yaml) | `secret` |
| [`kickside.sso.providers.oidc/scopes`](https://github.com/kicksideai/providers/blob/main/sso-oidc/src/_index.yaml) | `json` |
| [`kickside.sso.providers.oidc/allow_unverified_email`](https://github.com/kicksideai/providers/blob/main/sso-oidc/src/_index.yaml) | `bool` |

## Links

- [KickSide](https://kickside.ai)
- [Module authoring](https://github.com/kicksideai/docs/blob/main/building-modules/index.md)
- [Wippy documentation](https://wippy.ai)
- [Wippy Hub](https://hub.wippy.ai/kickside/sso-oidc)

## License

[KickSide Community License 1.0](https://github.com/kicksideai/providers/blob/main/sso-oidc/LICENSE). Vendored dependencies retain their own licenses.
