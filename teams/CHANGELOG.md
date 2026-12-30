# Changelog

## [0.1.7](https://github.com/kicksideai/providers/compare/teams-v0.1.6...teams-v0.1.7) (2026-12-30)


### Bug Fixes

* **fireflies,salesforce,teams,mail-ses,mcp-client,airtable:** keep the provider's explanation and read rate limits from their status ([#568](https://github.com/kicksideai/providers/issues/568)) ([6466303](https://github.com/kicksideai/providers/commit/64663031314ed1cf8b6c16196a2cf133524ab63d))

## [0.1.6](https://github.com/kicksideai/providers/compare/teams-v0.1.5...teams-v0.1.6) (2026-12-30)


### Bug Fixes

* **discord,telegram,teams,airtable,webscout,wordpress:** remediate Wave 3 security and contract audit findings ([#530](https://github.com/kicksideai/providers/issues/530)) ([3f98ab3](https://github.com/kicksideai/providers/commit/3f98ab31e890a5a206ae435bbcbe758b398682a7))
* **telegram,discord,slack,microsoft,notion,teams,google,wordpress,mail-ses:** keep released behaviour for existing installations ([#562](https://github.com/kicksideai/providers/issues/562)) ([24ff3cd](https://github.com/kicksideai/providers/commit/24ff3cd16416f9187db52d8ef33b6060170fbcc6))

## [0.1.5](https://github.com/kicksideai/providers/compare/teams-v0.1.4...teams-v0.1.5) (2026-12-26)


### Bug Fixes

* **teams:** pass uppercase ASC order_by direction to component list_runtime_context ([#497](https://github.com/kicksideai/providers/issues/497)) ([37fca8d](https://github.com/kicksideai/providers/commit/37fca8d0df136db1b3f377c5d11a4d2e667e7f30))

## [0.1.4](https://github.com/kicksideai/providers/compare/teams-v0.1.3...teams-v0.1.4) (2026-12-26)


### Bug Fixes

* **providers:** redact 5xx HTTP errors, declare resource value_kind/private metadata, and enforce repo contract guards ([#488](https://github.com/kicksideai/providers/issues/488)) ([415736c](https://github.com/kicksideai/providers/commit/415736cd256c24129ea0f0d0093bbe2b7e233fc0))
* **security:** resolve Scan [#2](https://github.com/kicksideai/providers/issues/2)A findings in webscout, teams, kubernetes, kb10, and OAuth env vars ([#494](https://github.com/kicksideai/providers/issues/494)) ([aaf6e38](https://github.com/kicksideai/providers/commit/aaf6e382256c8ea92de1a845ec7de79601a1a01e))
* **teams,kubernetes,sso-github,webscout-brave,provider-text:** enforce JWKS verification, tighten origin/SSRF guards, and attach private egress deny policies ([#493](https://github.com/kicksideai/providers/issues/493)) ([9b4038c](https://github.com/kicksideai/providers/commit/9b4038cd9f32662c10bcb086398787da505aa5cd))

## [0.1.3](https://github.com/kicksideai/providers/compare/teams-v0.1.2...teams-v0.1.3) (2026-12-25)


### Bug Fixes

* **teams:** default public_router to app:api.public ([#481](https://github.com/kicksideai/providers/issues/481)) ([a548557](https://github.com/kicksideai/providers/commit/a548557b9720445a7928db34aab0139271fdfc8f))

## [0.1.2](https://github.com/kicksideai/providers/compare/teams-v0.1.1...teams-v0.1.2) (2026-12-25)


### Features

* **connections:** finish Kubernetes connection, unify bespoke connect UIs, and migrate all provider icons to offline tabler glyphs ([#473](https://github.com/kicksideai/providers/issues/473)) ([897238a](https://github.com/kicksideai/providers/commit/897238ab48905d2474cb17ae1b090c5611578b78))

## [0.1.1](https://github.com/kicksideai/providers/compare/teams-v0.1.0...teams-v0.1.1) (2026-12-25)


### Features

* **runpod,teams:** allow overriding API and OAuth base URLs via endpoint requirements ([#474](https://github.com/kicksideai/providers/issues/474)) ([2f6fd9b](https://github.com/kicksideai/providers/commit/2f6fd9ba3bf534039ff7940bb9a2fbe8cfd73f4b))

## 0.1.0 (2026-12-25)


### Features

* **connections:** polish setup forms and mark technical schema fields advanced ([#465](https://github.com/kicksideai/providers/issues/465)) ([9cf3163](https://github.com/kicksideai/providers/commit/9cf3163d79cacccb187197302aa97dbc010b7ee1))
* **teams:** add Microsoft Teams Bot Framework channel provider ([#456](https://github.com/kicksideai/providers/issues/456)) ([98e222a](https://github.com/kicksideai/providers/commit/98e222a3c892b09038da57c8aa50e40c3f25e5b8))
