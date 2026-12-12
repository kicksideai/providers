<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# kickside/wordpress

WordPress application-password connections with reader tools for posts,
pages, categories and tags, and a writer that only saves drafts.

This module installs independently into a [KickSide](https://kickside.ai) host.

## Quick start

In **System → Modules**, select the package from the Wippy Hub and review its
requirements. For CLI dependency setup, run from the host application directory:

```sh
wippy add kickside/wordpress
wippy install
```

Apply host bindings and migrations through the application install plan.
In WordPress, create an application password for the user the agents will act
as (Users, Profile, Application Passwords). Then create a WordPress connection
with the site URL, that username and the application password.

## Key concepts

Provider registry declarations expose capabilities to the host. Connections
keep user credentials in private context; shared contracts define how agents
and application modules call those capabilities. The Draft Writer can create
and edit drafts but has no way to publish: a person publishes from WordPress.
See the [registry and API reference](src/README.md) for the module contract.

## Requirements

Wippy 0.3.x; repository validation uses the latest stable Wippy release. Use current Hub dependencies
for the contracts declared by the module. WordPress 5.6 or later over HTTPS.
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
afterward.
