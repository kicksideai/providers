<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# KickSide Mail for Amazon SES

This driver delivers messages from KickSide Mail through the Amazon SES v2 `SendEmail` API. It signs each request with AWS Signature Version 4 and sends regular and inline attachments as SES simple-content attachments.

## Install

Install `kickside/mail-ses` alongside KickSide Mail and Settings. `api_base_url` defaults to `https://email.us-east-1.amazonaws.com/v2/email/outbound-emails`. To send from another region, pass the same URL with that region in the host. The same value sets the destination and its outbound HTTP grant, and the driver requires the `/v2/email/outbound-emails` path. The driver signs for the region in an `email.<region>.amazonaws.com` host. Set `signing_region` only for an endpoint whose host names no region; it must match the host when the host names one.

## Settings

The driver declares Settings definitions only, in the `kickside.mail.ses` namespace. Mail’s block, **Settings → Integrations → Mail**, shows them for every admitted driver. Settings also gives the namespace a generated entry of its own while Mail’s block does not claim it. Set `access_key_id` and `secret_access_key` for an IAM user allowed to call `ses:SendEmail`; the secret is stored encrypted. `configuration_set` optionally names an SES configuration set for every message. The **Administer Amazon SES mail delivery** capability grants access to the driver’s registry declarations for its settings. Platform Settings controls authorization to edit settings.

The sender address must be a verified SES identity in the sending region. While the account is in the SES sandbox, recipients must be verified as well.

## Contract and tools

`kickside.mail.ses:transport` implements the Mail `send` and `status` methods. `send` uses Mail’s delivery deadline and returns the SES `MessageId` when SES supplies one. `status` reports display data, the settings namespace, limits of 50 recipients and 40,000,000 bytes, and `idempotent: false`. A missing or invalid setting returns `ready: false`, a setup code, and a reason. An invalid delivery endpoint or signing region reports `ready: false` with `provider_endpoint_invalid`.

Mail discovers and opens the binding through the transports group. Amazon SES contributes this policy to the group.

```yaml
- name: transport_open
  kind: security.policy
  meta: { private: true }
  groups: [kickside.mail.security:transports]
  policy:
    resources: [kickside.mail.ses:transport]
    actions: [contract.open]
    effect: allow
```

Use KickSide Mail’s contract, tools, and automation destination to send messages under the installation’s sender policy.

## Error codes

```text
Code                               Kind               Retryable
attachment_encoding_failed         Source error       Source flag
authorization_refused              PermissionDenied   No
clock_skew                         Invalid            No
configuration_set_not_found        Invalid            No
credentials_invalid                PermissionDenied   No
delivery_deadline_exceeded         Unavailable        Yes
delivery_deadline_invalid          Invalid            No
invalid_attachment                 Invalid            No
invalid_config                     Invalid            No
invalid_content_id                 Invalid            No
message_encoding_failed            Source error       Source flag
message_rejected                   Invalid            No
provider_endpoint_invalid          Invalid            No
provider_rejected                  Internal           No
provider_request_failed            Source error       Source flag
provider_transport_failed          Unavailable        Yes
provider_unavailable               Unavailable        Yes
quota_exhausted                    RateLimited        No
rate_limited                       RateLimited        Yes
request_rejected                   Invalid            No
request_signing_failed             Internal           No
sender_or_recipient_not_allowed    PermissionDenied   No
settings_read_failed               Internal           No
```

[Mail’s driver authoring guide](https://github.com/kicksideai/components/blob/main/mail/docs/DRIVERS.md) covers the transport contract, policies, helpers, and runnable example.

## Development

Use Wippy v0.3.70a, Make, and Python 3 with PyYAML. The harness uses the sibling `components/mail`, `kickside`, and `converters` checkouts. Delivery goes to a loopback HTTPS SES stub that records the signed request.

```sh
make verify
```

`make verify` uses the pinned harness lock and runs validation and the fresh SQLite harness. Use `make lockrefresh` to update the lock explicitly. For PostgreSQL, create a dedicated test database and run
`make test-pg WIPPY_ARGS="--set vars.pg_host=$PGHOST --set vars.pg_port=$PGPORT --set vars.pg_database=$PGDATABASE"`.
Drop the database after the run.
