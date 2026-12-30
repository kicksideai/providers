# Changelog

## [0.1.6](https://github.com/kicksideai/providers/compare/salesforce-v0.1.5...salesforce-v0.1.6) (2026-12-30)


### Bug Fixes

* **providers:** keep module access as released, so an update leaves member credentials valid ([#570](https://github.com/kicksideai/providers/issues/570)) ([d86d22e](https://github.com/kicksideai/providers/commit/d86d22e531b30909cd92ce566055b45abe574aad))

## [0.1.5](https://github.com/kicksideai/providers/compare/salesforce-v0.1.4...salesforce-v0.1.5) (2026-12-30)


### Bug Fixes

* **fireflies,salesforce,teams,mail-ses,mcp-client,airtable:** keep the provider's explanation and read rate limits from their status ([#568](https://github.com/kicksideai/providers/issues/568)) ([6466303](https://github.com/kicksideai/providers/commit/64663031314ed1cf8b6c16196a2cf133524ab63d))

## [0.1.4](https://github.com/kicksideai/providers/compare/salesforce-v0.1.3...salesforce-v0.1.4) (2026-12-30)


### Bug Fixes

* **atlassian,gitlab,github,hubspot,salesforce,box,dropbox,fireflies,phantombuster:** connect to the addresses the installation declares ([#563](https://github.com/kicksideai/providers/issues/563)) ([06f7d09](https://github.com/kicksideai/providers/commit/06f7d098f12f5959ee70479846e99474e7501802))
* **simplefin,fireflies,phantombuster,box,dropbox,salesforce,bitbucket:** remediate Waves 4–5 security and contract audit findings ([#531](https://github.com/kicksideai/providers/issues/531)) ([9170499](https://github.com/kicksideai/providers/commit/9170499a5dd0c3949b34d5fd0a6eb1b0cccd66f2))

## [0.1.3](https://github.com/kicksideai/providers/compare/salesforce-v0.1.2...salesforce-v0.1.3) (2026-12-26)


### Bug Fixes

* **providers:** redact 5xx HTTP errors, declare resource value_kind/private metadata, and enforce repo contract guards ([#488](https://github.com/kicksideai/providers/issues/488)) ([415736c](https://github.com/kicksideai/providers/commit/415736cd256c24129ea0f0d0093bbe2b7e233fc0))
* **security:** resolve Scan [#2](https://github.com/kicksideai/providers/issues/2)A findings in webscout, teams, kubernetes, kb10, and OAuth env vars ([#494](https://github.com/kicksideai/providers/issues/494)) ([aaf6e38](https://github.com/kicksideai/providers/commit/aaf6e382256c8ea92de1a845ec7de79601a1a01e))

## [0.1.2](https://github.com/kicksideai/providers/compare/salesforce-v0.1.1...salesforce-v0.1.2) (2026-12-25)


### Features

* **connections:** finish Kubernetes connection, unify bespoke connect UIs, and migrate all provider icons to offline tabler glyphs ([#473](https://github.com/kicksideai/providers/issues/473)) ([897238a](https://github.com/kicksideai/providers/commit/897238ab48905d2474cb17ae1b090c5611578b78))

## [0.1.1](https://github.com/kicksideai/providers/compare/salesforce-v0.1.0...salesforce-v0.1.1) (2026-12-25)


### Bug Fixes

* **providers:** restrict secret settings reads, require HTTPS endpoints, and extend secret contract tests ([#466](https://github.com/kicksideai/providers/issues/466)) ([4462f3f](https://github.com/kicksideai/providers/commit/4462f3ff93c56d4a0faebb58c12b5e02362f62b1))

## 0.1.0 (2026-12-24)


### Features

* **salesforce:** add read-only Salesforce connector module ([#443](https://github.com/kicksideai/providers/issues/443)) ([114b4e0](https://github.com/kicksideai/providers/commit/114b4e0e41a9d413cdcf5b5a63825c648766bd04))
