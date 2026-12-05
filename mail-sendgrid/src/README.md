<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# KickSide Mail for SendGrid

This driver delivers messages from KickSide Mail through SendGrid. Set an API key with Mail Send permission and configure a verified sender in KickSide Mail. Delivery succeeds when SendGrid accepts the request with HTTP 202.

## Install

Install `kickside/mail-sendgrid` alongside KickSide Mail and Settings. `api_base_url` defaults to `https://api.sendgrid.com/v3/mail/send`. The send function has outbound HTTP access to SendGrid’s `/v3/mail/send` endpoint. To override it, pass the complete delivery URL, including the path. The same value sets the destination and its outbound HTTP grant.

## Settings

The driver declares `kickside.mail.sendgrid` as its settings namespace in its Mail driver descriptor. Mail discovers the descriptor and shows the namespace with the shared settings card in **Settings → Integrations → Mail**. Select **SendGrid** there and set `api_key`, an encrypted secret. The **Administer SendGrid mail delivery** capability grants access to the driver’s registry declarations for its settings. Platform Settings controls authorization to edit settings.

## Contract and tools

`kickside.mail.sendgrid:transport` implements the Mail `send` and `status` methods. `send` uses Mail’s delivery deadline and reads the provider’s message ID from the `X-Message-Id` header on HTTP 202. `status` reports display data, the settings namespace, limits of 1,000 recipients and 29,999,999 bytes, and `idempotent: false`. A missing or invalid API key returns `ready: false`, a setup code, and a reason. An invalid delivery endpoint reports `ready: false` with `provider_endpoint_invalid`.

Mail discovers and opens the binding through the transports group. SendGrid contributes this policy to the group.

```yaml
- name: transport_open
  kind: security.policy
  meta: { private: true }
  groups: [kickside.mail.security:transports]
  policy:
    resources: [kickside.mail.sendgrid:transport]
    actions: [contract.open]
    effect: allow
```

Use KickSide Mail’s contract, tools, and automation destination to send messages under the installation’s sender policy.

## Error codes

HTTP 401 and 403 map to `authorization_refused`. A 401 can also mean that the account has exhausted its plan allowance.

```text
Code                            Kind                Retryable
attachment_encoding_failed         Source error       Source flag
authorization_refused              PermissionDenied   No
delivery_deadline_exceeded         Unavailable        Yes
delivery_deadline_invalid          Invalid            No
invalid_config                     Invalid            No
message_encoding_failed            Source error       Source flag
message_rejected                   Invalid            No
provider_endpoint_invalid          Invalid            No
provider_rejected                  Internal           No
provider_request_failed            Source error       Source flag
provider_transport_failed          Unavailable        Yes
provider_unavailable               Unavailable        Yes
rate_limited                       RateLimited        Yes
settings_read_failed               Internal           No
```

[Mail’s driver authoring guide](https://github.com/kicksideai/components/blob/main/mail/docs/DRIVERS.md) covers the transport contract, policies, helpers, and runnable example.

## Development

Use Wippy v0.3.70a, Make, and Python 3 with PyYAML. The harness uses the sibling `components/mail`, `kickside`, and `converters` checkouts. Delivery goes to a loopback HTTPS SendGrid stub.

```sh
make setup
make verify
make postgres-up
make test-pg
make postgres-down
```

`make setup` resolves dependencies from Hub and loads the driver from this checkout. `make verify` checks the declarations and runs the SQLite harness. `make release-check` also dry-runs the Hub package. To use a separate PostgreSQL instance, pass its connection values through `WIPPY_ARGS`.

The documentation and structure checks use the Components checkout to compare against Mail’s public driver guide. Set `COMPONENTS_DIR` if that checkout uses a different path. The SQLite and PostgreSQL harnesses use the published Mail package.
Drop the database after the run.
