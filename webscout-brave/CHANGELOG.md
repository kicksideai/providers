# Changelog

## [0.1.18](https://github.com/kicksideai/providers/compare/webscout-brave-v0.1.17...webscout-brave-v0.1.18) (2026-12-30)


### Bug Fixes

* **code_execution,webscout,sso:** remediate Wave 6 security and contract audit findings ([#532](https://github.com/kicksideai/providers/issues/532)) ([cb200c7](https://github.com/kicksideai/providers/commit/cb200c770fec1833c6ab06464f4302fae764824c))
* **mcp-client,openapi,kb10,kubernetes,code_execution,webscout,llm-ocr,asr:** keep released behaviour for existing installations ([#564](https://github.com/kicksideai/providers/issues/564)) ([c9849bd](https://github.com/kicksideai/providers/commit/c9849bde6ca9c1fc820be6441bd05593ba81166a))

## [0.1.17](https://github.com/kicksideai/providers/compare/webscout-brave-v0.1.16...webscout-brave-v0.1.17) (2026-12-26)


### Bug Fixes

* **webscout:** deny cloud metadata egress on search providers for admin callers ([#507](https://github.com/kicksideai/providers/issues/507)) ([1d04ca3](https://github.com/kicksideai/providers/commit/1d04ca3c9fc317dbe6f2dd216ec5b694228a891d))

## [0.1.16](https://github.com/kicksideai/providers/compare/webscout-brave-v0.1.15...webscout-brave-v0.1.16) (2026-12-26)


### Bug Fixes

* **webscout:** rely on ambient private-IP policy for admin-configured search endpoints ([#501](https://github.com/kicksideai/providers/issues/501)) ([4d5f97c](https://github.com/kicksideai/providers/commit/4d5f97cf169945bd1fc38f43dfcc67ab3549841d))

## [0.1.15](https://github.com/kicksideai/providers/compare/webscout-brave-v0.1.14...webscout-brave-v0.1.15) (2026-12-26)


### Bug Fixes

* **teams,kubernetes,sso-github,webscout-brave,provider-text:** enforce JWKS verification, tighten origin/SSRF guards, and attach private egress deny policies ([#493](https://github.com/kicksideai/providers/issues/493)) ([9b4038c](https://github.com/kicksideai/providers/commit/9b4038cd9f32662c10bcb086398787da505aa5cd))

## [0.1.14](https://github.com/kicksideai/providers/compare/webscout-brave-v0.1.13...webscout-brave-v0.1.14) (2026-12-25)


### Features

* **connections:** finish Kubernetes connection, unify bespoke connect UIs, and migrate all provider icons to offline tabler glyphs ([#473](https://github.com/kicksideai/providers/issues/473)) ([897238a](https://github.com/kicksideai/providers/commit/897238ab48905d2474cb17ae1b090c5611578b78))

## [0.1.13](https://github.com/kicksideai/providers/compare/webscout-brave-v0.1.12...webscout-brave-v0.1.13) (2026-12-25)


### Features

* **webscout-tavily,webscout-brave:** allow overriding API base URL via endpoint_api requirement ([#472](https://github.com/kicksideai/providers/issues/472)) ([4280e87](https://github.com/kicksideai/providers/commit/4280e876cd72d6b8926d0c700b4fc4faf35d7472))

## [0.1.12](https://github.com/kicksideai/providers/compare/webscout-brave-v0.1.11...webscout-brave-v0.1.12) (2026-12-25)


### Bug Fixes

* **providers:** restrict secret settings reads, require HTTPS endpoints, and extend secret contract tests ([#466](https://github.com/kicksideai/providers/issues/466)) ([4462f3f](https://github.com/kicksideai/providers/commit/4462f3ff93c56d4a0faebb58c12b5e02362f62b1))

## [0.1.11](https://github.com/kicksideai/providers/compare/webscout-brave-v0.1.10...webscout-brave-v0.1.11) (2026-12-22)


### Bug Fixes

* each module's description says what a person can do with it ([#381](https://github.com/kicksideai/providers/issues/381)) ([efd8d9b](https://github.com/kicksideai/providers/commit/efd8d9b7fd1554d77891a110b2b9c68829f13b9c))

## [0.1.10](https://github.com/kicksideai/providers/compare/webscout-brave-v0.1.9...webscout-brave-v0.1.10) (2026-12-13)


### Bug Fixes

* address provider audit findings ([#320](https://github.com/kicksideai/providers/issues/320)) ([c8051de](https://github.com/kicksideai/providers/commit/c8051de07ecd02bd4c24e21d24163b8e0439ce0a))

## [0.1.9](https://github.com/kicksideai/providers/compare/webscout-brave-v0.1.8...webscout-brave-v0.1.9) (2026-12-12)


### Bug Fixes

* keep credentials out of provider failure reports ([#305](https://github.com/kicksideai/providers/issues/305)) ([6edfba3](https://github.com/kicksideai/providers/commit/6edfba305b11ce110744c030a3629d3a7de8ff8d))

## [0.1.8](https://github.com/kicksideai/providers/compare/webscout-brave-v0.1.7...webscout-brave-v0.1.8) (2026-11-19)


### Bug Fixes

* trim text without pattern backtracking ([#134](https://github.com/kicksideai/providers/issues/134)) ([c8189a8](https://github.com/kicksideai/providers/commit/c8189a834b10bee5832d9c67fbe32d12c0c2acad))

## [0.1.7](https://github.com/kicksideai/providers/compare/webscout-brave-v0.1.6...webscout-brave-v0.1.7) (2026-11-06)


### Features

* **memory:** typed long-term memory configured by the Memory trait ([#53](https://github.com/kicksideai/providers/issues/53)) ([9e5d646](https://github.com/kicksideai/providers/commit/9e5d6468593148ab57ae1b7bfe856b518aaec16f))

## [0.1.6](https://github.com/kicksideai/providers/compare/webscout-brave-v0.1.5...webscout-brave-v0.1.6) (2026-10-23)


### Bug Fixes

* require compatible Webscout core in search providers ([e570da2](https://github.com/kicksideai/providers/commit/e570da2ecc866d996b777e987338f95e35ee35b2))

## 0.1.3 (2026-10-08)

- fix: bind Security in provider hosts and inspect supplied configs (88d42b29)
- chore: refresh locks to latest published dependencies (61715074)
- Add selectable module access policies and native scope tests (5ae4742d)
- test: declare local siblings and refresh provider harness dependencies (38657c34)
- fix(webscout-brave): expose module README through its definition (475288cd)

## 0.1.2

Current published Hub version.
