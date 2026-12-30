# Changelog

## [0.1.10](https://github.com/kicksideai/providers/compare/airtable-v0.1.9...airtable-v0.1.10) (2026-12-30)


### Bug Fixes

* **fireflies,salesforce,teams,mail-ses,mcp-client,airtable:** keep the provider's explanation and read rate limits from their status ([#568](https://github.com/kicksideai/providers/issues/568)) ([6466303](https://github.com/kicksideai/providers/commit/64663031314ed1cf8b6c16196a2cf133524ab63d))

## [0.1.9](https://github.com/kicksideai/providers/compare/airtable-v0.1.8...airtable-v0.1.9) (2026-12-30)


### Bug Fixes

* **discord,telegram,teams,airtable,webscout,wordpress:** remediate Wave 3 security and contract audit findings ([#530](https://github.com/kicksideai/providers/issues/530)) ([3f98ab3](https://github.com/kicksideai/providers/commit/3f98ab31e890a5a206ae435bbcbe758b398682a7))

## [0.1.8](https://github.com/kicksideai/providers/compare/airtable-v0.1.7...airtable-v0.1.8) (2026-12-26)


### Bug Fixes

* **providers:** redact 5xx HTTP errors, declare resource value_kind/private metadata, and enforce repo contract guards ([#488](https://github.com/kicksideai/providers/issues/488)) ([415736c](https://github.com/kicksideai/providers/commit/415736cd256c24129ea0f0d0093bbe2b7e233fc0))
* **security:** resolve Scan [#2](https://github.com/kicksideai/providers/issues/2)A findings in webscout, teams, kubernetes, kb10, and OAuth env vars ([#494](https://github.com/kicksideai/providers/issues/494)) ([aaf6e38](https://github.com/kicksideai/providers/commit/aaf6e382256c8ea92de1a845ec7de79601a1a01e))

## [0.1.7](https://github.com/kicksideai/providers/compare/airtable-v0.1.6...airtable-v0.1.7) (2026-12-25)


### Features

* **connections:** finish Kubernetes connection, unify bespoke connect UIs, and migrate all provider icons to offline tabler glyphs ([#473](https://github.com/kicksideai/providers/issues/473)) ([897238a](https://github.com/kicksideai/providers/commit/897238ab48905d2474cb17ae1b090c5611578b78))

## [0.1.6](https://github.com/kicksideai/providers/compare/airtable-v0.1.5...airtable-v0.1.6) (2026-12-25)


### Bug Fixes

* **providers:** restrict secret settings reads, require HTTPS endpoints, and extend secret contract tests ([#466](https://github.com/kicksideai/providers/issues/466)) ([4462f3f](https://github.com/kicksideai/providers/commit/4462f3ff93c56d4a0faebb58c12b5e02362f62b1))

## [0.1.5](https://github.com/kicksideai/providers/compare/airtable-v0.1.4...airtable-v0.1.5) (2026-12-24)


### Features

* **airtable:** ask before write tools run ([#355](https://github.com/kicksideai/providers/issues/355)) ([3e84134](https://github.com/kicksideai/providers/commit/3e84134654ed4ff99bba6615fa3f12e80601ea46))

## [0.1.4](https://github.com/kicksideai/providers/compare/airtable-v0.1.3...airtable-v0.1.4) (2026-12-22)


### Bug Fixes

* each module's description says what a person can do with it ([#381](https://github.com/kicksideai/providers/issues/381)) ([efd8d9b](https://github.com/kicksideai/providers/commit/efd8d9b7fd1554d77891a110b2b9c68829f13b9c))

## [0.1.3](https://github.com/kicksideai/providers/compare/airtable-v0.1.2...airtable-v0.1.3) (2026-11-19)


### Bug Fixes

* require compatible encrypted provider dependencies ([#173](https://github.com/kicksideai/providers/issues/173)) ([508276b](https://github.com/kicksideai/providers/commit/508276b3183236b644609b48eae680e671fa6b89))

## [0.1.2](https://github.com/kicksideai/providers/compare/airtable-v0.1.1...airtable-v0.1.2) (2026-11-18)


### Bug Fixes

* declare encrypted provider credentials and trusted runtime access ([#105](https://github.com/kicksideai/providers/issues/105)) ([42cab0e](https://github.com/kicksideai/providers/commit/42cab0e6f4ddd00da4d56e3d2ab48b18cabe41ba))
* **test:** expose get_runtime_context in HTTP connection fixtures ([#126](https://github.com/kicksideai/providers/issues/126)) ([016066a](https://github.com/kicksideai/providers/commit/016066a02e1254f9c63aba938359b7a82fa7617e))

## [0.1.1](https://github.com/kicksideai/providers/compare/airtable-v0.1.0...airtable-v0.1.1) (2026-10-24)


### Bug Fixes

* **providers:** declare Connection capability floors ([#45](https://github.com/kicksideai/providers/issues/45)) ([84c3562](https://github.com/kicksideai/providers/commit/84c3562b06d6c4fe18b2a43be7eac01fab32b814))

## 0.1.0 (2026-10-21)


### Features

* add native Notion Linear Airtable Dropbox and Box providers ([#12](https://github.com/kicksideai/providers/issues/12)) ([ed0c853](https://github.com/kicksideai/providers/commit/ed0c85389f9b245df2837e708f70e40f2a4c4943))


### Bug Fixes

* **airtable:** redact webhook signing secrets from tool results ([#14](https://github.com/kicksideai/providers/issues/14)) ([dc682ce](https://github.com/kicksideai/providers/commit/dc682ce44ec55eaa5682f923291fbf7f7894e928))
