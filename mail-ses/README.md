<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# KickSide Mail for Amazon SES

This driver delivers messages from KickSide Mail through the Amazon SES v2 API. Set the access key of an IAM user allowed to call `ses:SendEmail` and send from an identity verified in the sending region. SES has no idempotency key on its delivery request.

[Module documentation](src/README.md) covers setup, contracts, error codes, and development commands.

[Mail’s driver authoring guide](https://github.com/kicksideai/components/blob/main/mail/docs/DRIVERS.md) covers the transport contract, policies, helpers, and runnable example.
