<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# kickside/sso-microsoft

Microsoft Entra OIDC login provider for the KickSide SSO framework.

This module installs independently into a [KickSide](https://kickside.ai) host.

## Quick start

In **System → Modules**, select the package from the Wippy Hub and review its
requirements. For CLI dependency setup, run from the host application directory:

```sh
wippy add kickside/sso-microsoft
wippy install
```

Apply host bindings and migrations through the application install plan.
Configure the Entra OIDC client, tenant settings, and callback URI, then enable the provider in SSO settings.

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

1. In the [Microsoft Entra admin center](https://entra.microsoft.com), open
   **App registrations** and select **New registration**.
2. Choose who can sign in. For your company only, choose accounts in this
   organizational directory.
3. Add a redirect URI of type **Web**:
   `https://<your KickSide address>/api/public/sso/microsoft/callback`
4. Copy the **Application (client) ID** and the **Directory (tenant) ID** from the
   app's **Overview**.
5. Under **Certificates & secrets**, create a client secret and copy its value.
6. In KickSide, open **System → Settings → SSO**, enter the client ID,
   the client secret and the tenant ID,
   turn the provider on and save.

### Settings

| Setting | Type |
| --- | --- |
| [`kickside.sso.providers.microsoft/enabled`](https://github.com/kicksideai/providers/blob/main/sso-microsoft/src/_index.yaml) | `bool` |
| [`kickside.sso.providers.microsoft/client_id`](https://github.com/kicksideai/providers/blob/main/sso-microsoft/src/_index.yaml) | `string` |
| [`kickside.sso.providers.microsoft/client_secret`](https://github.com/kicksideai/providers/blob/main/sso-microsoft/src/_index.yaml) | `secret` |
| [`kickside.sso.providers.microsoft/tenant`](https://github.com/kicksideai/providers/blob/main/sso-microsoft/src/_index.yaml) | `string` |
| [`kickside.sso.providers.microsoft/scopes`](https://github.com/kicksideai/providers/blob/main/sso-microsoft/src/_index.yaml) | `json` |

### Tenant

Set your own tenant ID or domain to admit only your company. Its email addresses
find existing accounts.

With `organizations`, `common` or `consumers`, people from other companies or with
personal accounts can sign in too. An email address then finds or creates an account
only when Microsoft confirms it with the optional claim `xms_edov`. People who are
already linked sign in without it.

To add the claim:

1. In the Microsoft Entra admin center, open **App registrations** and select your app.
2. Open **Token configuration** and select **Add optional claim**.
3. Select the token type **ID**, select `email` and `xms_edov`, and select **Add**.
4. If `xms_edov` is not in the list, open **Manifest**, add both claims under
   `optionalClaims`, keep the claims that are already there, and select **Save**:

   ```json
   "optionalClaims": {
       "idToken": [
           { "name": "email", "essential": false },
           { "name": "xms_edov", "essential": false }
       ]
   }
   ```

## Links

- [KickSide](https://kickside.ai)
- [Module authoring](https://github.com/kicksideai/docs/blob/main/building-modules/index.md)
- [Wippy documentation](https://wippy.ai)
- [Wippy Hub](https://hub.wippy.ai/kickside/sso-microsoft)

## License

[KickSide Community License 1.0](https://github.com/kicksideai/providers/blob/main/sso-microsoft/LICENSE). Vendored dependencies retain their own licenses.

### Host requirements

Bind these exact requirement IDs through the module’s dependency declaration
or Hub plan. Existing explicit bindings take precedence over defaults.

| Requirement | Declared default |
| --- | --- |
| [`kickside.sso.providers.microsoft:endpoint_issuer_template`](https://github.com/kicksideai/providers/blob/main/sso-microsoft/src/_index.yaml) | `https://login.microsoftonline.com/{tenant}/v2.0` |
