# Changelog

## [0.1.9](https://github.com/kicksideai/providers/compare/notion-v0.1.8...notion-v0.1.9) (2026-12-30)


### Features

* **slack,microsoft,notion:** upgrade shortlist connectors to full KickSide parity ([#514](https://github.com/kicksideai/providers/issues/514)) ([4db9f58](https://github.com/kicksideai/providers/commit/4db9f5853e7065860fe21f8bf428657ebe4ea22e))


### Bug Fixes

* **google,slack,notion,stripe,github,atlassian,simplefin,discord:** list every synced item before cleanup ([#557](https://github.com/kicksideai/providers/issues/557)) ([3c5a216](https://github.com/kicksideai/providers/commit/3c5a216c2391e8dbee7e30ef3b5ea9983d5f9df0))
* **telegram,discord,slack,microsoft,notion,teams,google,wordpress,mail-ses:** keep released behaviour for existing installations ([#562](https://github.com/kicksideai/providers/issues/562)) ([24ff3cd](https://github.com/kicksideai/providers/commit/24ff3cd16416f9187db52d8ef33b6060170fbcc6))

## [0.1.8](https://github.com/kicksideai/providers/compare/notion-v0.1.7...notion-v0.1.8) (2026-12-26)


### Bug Fixes

* **providers:** redact 5xx HTTP errors, declare resource value_kind/private metadata, and enforce repo contract guards ([#488](https://github.com/kicksideai/providers/issues/488)) ([415736c](https://github.com/kicksideai/providers/commit/415736cd256c24129ea0f0d0093bbe2b7e233fc0))
* **security:** resolve Scan [#2](https://github.com/kicksideai/providers/issues/2)A findings in webscout, teams, kubernetes, kb10, and OAuth env vars ([#494](https://github.com/kicksideai/providers/issues/494)) ([aaf6e38](https://github.com/kicksideai/providers/commit/aaf6e382256c8ea92de1a845ec7de79601a1a01e))

## [0.1.7](https://github.com/kicksideai/providers/compare/notion-v0.1.6...notion-v0.1.7) (2026-12-25)


### Features

* **connections:** finish Kubernetes connection, unify bespoke connect UIs, and migrate all provider icons to offline tabler glyphs ([#473](https://github.com/kicksideai/providers/issues/473)) ([897238a](https://github.com/kicksideai/providers/commit/897238ab48905d2474cb17ae1b090c5611578b78))

## [0.1.6](https://github.com/kicksideai/providers/compare/notion-v0.1.5...notion-v0.1.6) (2026-12-25)


### Bug Fixes

* **providers:** restrict secret settings reads, require HTTPS endpoints, and extend secret contract tests ([#466](https://github.com/kicksideai/providers/issues/466)) ([4462f3f](https://github.com/kicksideai/providers/commit/4462f3ff93c56d4a0faebb58c12b5e02362f62b1))

## [0.1.5](https://github.com/kicksideai/providers/compare/notion-v0.1.4...notion-v0.1.5) (2026-12-24)


### Features

* **notion:** ask before write tools run ([#369](https://github.com/kicksideai/providers/issues/369)) ([dcabfc5](https://github.com/kicksideai/providers/commit/dcabfc5b1c837e67296cb100b01cd524549d3656))

## [0.1.4](https://github.com/kicksideai/providers/compare/notion-v0.1.3...notion-v0.1.4) (2026-12-22)


### Bug Fixes

* each module's description says what a person can do with it ([#381](https://github.com/kicksideai/providers/issues/381)) ([efd8d9b](https://github.com/kicksideai/providers/commit/efd8d9b7fd1554d77891a110b2b9c68829f13b9c))

## [0.1.3](https://github.com/kicksideai/providers/compare/notion-v0.1.2...notion-v0.1.3) (2026-11-19)


### Bug Fixes

* require compatible encrypted provider dependencies ([#173](https://github.com/kicksideai/providers/issues/173)) ([508276b](https://github.com/kicksideai/providers/commit/508276b3183236b644609b48eae680e671fa6b89))

## [0.1.2](https://github.com/kicksideai/providers/compare/notion-v0.1.1...notion-v0.1.2) (2026-11-18)


### Bug Fixes

* declare encrypted provider credentials and trusted runtime access ([#105](https://github.com/kicksideai/providers/issues/105)) ([42cab0e](https://github.com/kicksideai/providers/commit/42cab0e6f4ddd00da4d56e3d2ab48b18cabe41ba))
* **test:** expose get_runtime_context in HTTP connection fixtures ([#126](https://github.com/kicksideai/providers/issues/126)) ([016066a](https://github.com/kicksideai/providers/commit/016066a02e1254f9c63aba938359b7a82fa7617e))

## [0.1.1](https://github.com/kicksideai/providers/compare/notion-v0.1.0...notion-v0.1.1) (2026-10-21)


### Bug Fixes

* **providers:** keep protocol serializers in their owning modules ([#17](https://github.com/kicksideai/providers/issues/17)) ([8eabfa9](https://github.com/kicksideai/providers/commit/8eabfa9188f517e35d9eabaaeb210ea89c46e9a3))

## 0.1.0 (2026-10-21)


### Features

* add native Notion Linear Airtable Dropbox and Box providers ([#12](https://github.com/kicksideai/providers/issues/12)) ([ed0c853](https://github.com/kicksideai/providers/commit/ed0c85389f9b245df2837e708f70e40f2a4c4943))
