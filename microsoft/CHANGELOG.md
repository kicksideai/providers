# Changelog

## [0.1.4](https://github.com/kicksideai/providers/compare/microsoft-v0.1.3...microsoft-v0.1.4) (2026-12-30)


### Features

* **slack,microsoft,notion:** upgrade shortlist connectors to full KickSide parity ([#514](https://github.com/kicksideai/providers/issues/514)) ([4db9f58](https://github.com/kicksideai/providers/commit/4db9f5853e7065860fe21f8bf428657ebe4ea22e))


### Bug Fixes

* **telegram,discord,slack,microsoft,notion,teams,google,wordpress,mail-ses:** keep released behaviour for existing installations ([#562](https://github.com/kicksideai/providers/issues/562)) ([24ff3cd](https://github.com/kicksideai/providers/commit/24ff3cd16416f9187db52d8ef33b6060170fbcc6))

## [0.1.3](https://github.com/kicksideai/providers/compare/microsoft-v0.1.2...microsoft-v0.1.3) (2026-12-26)


### Bug Fixes

* **providers:** redact 5xx HTTP errors, declare resource value_kind/private metadata, and enforce repo contract guards ([#488](https://github.com/kicksideai/providers/issues/488)) ([415736c](https://github.com/kicksideai/providers/commit/415736cd256c24129ea0f0d0093bbe2b7e233fc0))
* **security:** resolve Scan [#2](https://github.com/kicksideai/providers/issues/2)A findings in webscout, teams, kubernetes, kb10, and OAuth env vars ([#494](https://github.com/kicksideai/providers/issues/494)) ([aaf6e38](https://github.com/kicksideai/providers/commit/aaf6e382256c8ea92de1a845ec7de79601a1a01e))

## [0.1.2](https://github.com/kicksideai/providers/compare/microsoft-v0.1.1...microsoft-v0.1.2) (2026-12-25)


### Features

* **connections:** finish Kubernetes connection, unify bespoke connect UIs, and migrate all provider icons to offline tabler glyphs ([#473](https://github.com/kicksideai/providers/issues/473)) ([897238a](https://github.com/kicksideai/providers/commit/897238ab48905d2474cb17ae1b090c5611578b78))
* **microsoft,openapi,stripe-connection:** allow host-configured endpoint_api overrides ([#475](https://github.com/kicksideai/providers/issues/475)) ([f20c951](https://github.com/kicksideai/providers/commit/f20c9517a7f0f3675b98289fb8641c7912e53791))

## [0.1.1](https://github.com/kicksideai/providers/compare/microsoft-v0.1.0...microsoft-v0.1.1) (2026-12-25)


### Features

* **microsoft:** add Microsoft 365 provider with Graph mailbox driver ([#455](https://github.com/kicksideai/providers/issues/455)) ([adf0717](https://github.com/kicksideai/providers/commit/adf0717b138903f18d070b613c2d828c900be1a7))


### Bug Fixes

* **providers:** restrict secret settings reads, require HTTPS endpoints, and extend secret contract tests ([#466](https://github.com/kicksideai/providers/issues/466)) ([4462f3f](https://github.com/kicksideai/providers/commit/4462f3ff93c56d4a0faebb58c12b5e02362f62b1))
