# Changelog

## [0.1.38](https://github.com/kicksideai/providers/compare/code-execution-v0.1.37...code-execution-v0.1.38) (2026-12-30)


### Bug Fixes

* **code_execution,webscout,sso:** remediate Wave 6 security and contract audit findings ([#532](https://github.com/kicksideai/providers/issues/532)) ([cb200c7](https://github.com/kicksideai/providers/commit/cb200c770fec1833c6ab06464f4302fae764824c))
* **mcp-client,openapi,kb10,kubernetes,code_execution,webscout,llm-ocr,asr:** keep released behaviour for existing installations ([#564](https://github.com/kicksideai/providers/issues/564)) ([c9849bd](https://github.com/kicksideai/providers/commit/c9849bde6ca9c1fc820be6441bd05593ba81166a))

## [0.1.37](https://github.com/kicksideai/providers/compare/code-execution-v0.1.36...code-execution-v0.1.37) (2026-12-26)


### Bug Fixes

* **providers:** redact 5xx HTTP errors, declare resource value_kind/private metadata, and enforce repo contract guards ([#488](https://github.com/kicksideai/providers/issues/488)) ([415736c](https://github.com/kicksideai/providers/commit/415736cd256c24129ea0f0d0093bbe2b7e233fc0))

## [0.1.36](https://github.com/kicksideai/providers/compare/code-execution-v0.1.35...code-execution-v0.1.36) (2026-12-25)


### Bug Fixes

* **providers:** remove hardcoded app targets/defaults, redact 5xx responses, and preserve Telegram polling errors ([#484](https://github.com/kicksideai/providers/issues/484)) ([ed196ab](https://github.com/kicksideai/providers/commit/ed196ab628b81b5338715e7a145547da08e03eda))

## [0.1.35](https://github.com/kicksideai/providers/compare/code-execution-v0.1.34...code-execution-v0.1.35) (2026-12-25)


### Bug Fixes

* **code_execution:** bound sandbox allocations with a per-run byte budget ([#461](https://github.com/kicksideai/providers/issues/461)) ([03e882d](https://github.com/kicksideai/providers/commit/03e882ddc6a2744fcee97eb1be19caef5abd4088))

## [0.1.34](https://github.com/kicksideai/providers/compare/code-execution-v0.1.33...code-execution-v0.1.34) (2026-12-24)


### Features

* **code_execution:** ask before code run tools run ([#359](https://github.com/kicksideai/providers/issues/359)) ([827d69b](https://github.com/kicksideai/providers/commit/827d69b572ef1f2defa0ee7546d85d6bb7fe6b9a))

## [0.1.33](https://github.com/kicksideai/providers/compare/code-execution-v0.1.32...code-execution-v0.1.33) (2026-12-24)


### Bug Fixes

* **modules:** ship user-facing Hub READMEs and add contract guard ([#435](https://github.com/kicksideai/providers/issues/435)) ([60246b1](https://github.com/kicksideai/providers/commit/60246b1ffd74bf9c6157bf0cf197a7cb9e84e985))

## [0.1.32](https://github.com/kicksideai/providers/compare/code-execution-v0.1.31...code-execution-v0.1.32) (2026-12-23)


### Features

* **code-execution:** code in work an agent started can't run a tool that asks for approval ([#379](https://github.com/kicksideai/providers/issues/379)) ([1ecf3e7](https://github.com/kicksideai/providers/commit/1ecf3e70278d15bf13db1ad33296333797b9fd44))

## [0.1.31](https://github.com/kicksideai/providers/compare/code-execution-v0.1.30...code-execution-v0.1.31) (2026-12-22)


### Bug Fixes

* each module's description says what a person can do with it ([#381](https://github.com/kicksideai/providers/issues/381)) ([efd8d9b](https://github.com/kicksideai/providers/commit/efd8d9b7fd1554d77891a110b2b9c68829f13b9c))

## [0.1.30](https://github.com/kicksideai/providers/compare/code-execution-v0.1.29...code-execution-v0.1.30) (2026-11-28)


### Bug Fixes

* **ui:** adopt SDK 0.0.71 lifecycle helpers ([#122](https://github.com/kicksideai/providers/issues/122)) ([ff78052](https://github.com/kicksideai/providers/commit/ff78052d535c03ba6be92979f1792f475724b8e0))

## [0.1.29](https://github.com/kicksideai/providers/compare/code-execution-v0.1.28...code-execution-v0.1.29) (2026-11-19)


### Bug Fixes

* trim text without pattern backtracking ([#134](https://github.com/kicksideai/providers/issues/134)) ([c8189a8](https://github.com/kicksideai/providers/commit/c8189a834b10bee5832d9c67fbe32d12c0c2acad))

## [0.1.28](https://github.com/kicksideai/providers/compare/code-execution-v0.1.27...code-execution-v0.1.28) (2026-11-17)


### Bug Fixes

* preserve web component host contracts and eager bundles ([#73](https://github.com/kicksideai/providers/issues/73)) ([1a81d7c](https://github.com/kicksideai/providers/commit/1a81d7cfc40dc9b85e44705f3cf0e5ae4acde29a))

## [0.1.27](https://github.com/kicksideai/providers/compare/code-execution-v0.1.26...code-execution-v0.1.27) (2026-11-10)


### Bug Fixes

* rebuild packages without baked default bindings ([#86](https://github.com/kicksideai/providers/issues/86)) ([9aa1692](https://github.com/kicksideai/providers/commit/9aa1692de34f52ccbeedc6e8630907867e831b70))

## [0.1.26](https://github.com/kicksideai/providers/compare/code-execution-v0.1.25...code-execution-v0.1.26) (2026-11-08)


### Bug Fixes

* **code_execution:** discover unrestricted tools without eager prompt catalogs ([#76](https://github.com/kicksideai/providers/issues/76)) ([76d8779](https://github.com/kicksideai/providers/commit/76d877959d6fa90fb82c1cd1c63f21b16b39c7e4))

## [0.1.25](https://github.com/kicksideai/providers/compare/code-execution-v0.1.24...code-execution-v0.1.25) (2026-11-06)


### Features

* **memory:** typed long-term memory configured by the Memory trait ([#53](https://github.com/kicksideai/providers/issues/53)) ([9e5d646](https://github.com/kicksideai/providers/commit/9e5d6468593148ab57ae1b7bfe856b518aaec16f))

## [0.1.24](https://github.com/kicksideai/providers/compare/code-execution-v0.1.23...code-execution-v0.1.24) (2026-11-06)


### Performance Improvements

* **code_execution:** resolve SDK tools on demand ([#63](https://github.com/kicksideai/providers/issues/63)) ([e780dff](https://github.com/kicksideai/providers/commit/e780dffc8456d747c07eba1595d5c223b3b69010))

## [0.1.23](https://github.com/kicksideai/providers/compare/code-execution-v0.1.22...code-execution-v0.1.23) (2026-11-04)


### Bug Fixes

* **mcp-client:** show the MCP icon on OAuth connections ([ac820ae](https://github.com/kicksideai/providers/commit/ac820ae648f2a7cb1f1d8f90045aea937ba538f3))

## [0.1.22](https://github.com/kicksideai/providers/compare/code-execution-v0.1.21...code-execution-v0.1.22) (2026-10-23)


### Bug Fixes

* **code_execution:** preserve selected assist model ([#38](https://github.com/kicksideai/providers/issues/38)) ([fe105cd](https://github.com/kicksideai/providers/commit/fe105cd1e3417f12a18624363958158355c92b57))

## 0.1.18 (2026-10-08)

- fix: preserve native result bounds and refresh selected model limits (b9dc370d)
- fix: bound agent tool results and derive model checkpoint budgets (ff050198)
- chore: refresh locks to latest published dependencies (8f6ec35e)
- fix: bind Security in provider hosts and inspect supplied configs (88d42b29)
- build: rebuild bundles from source (1696370e)
- chore: refresh locks to latest published dependencies (61715074)
- Add selectable module access policies and native scope tests (5ae4742d)
- test: declare local siblings and refresh provider harness dependencies (38657c34)
- fix(release): retain published provider snapshot metadata and locks (b70f940e)
- test(code-execution): prove supported eval budget executes code (8467764e)

## 0.1.17

Current published Hub version.

## 0.1.15

Current published Hub version.
