# Changelog

## [0.1.8](https://github.com/kicksideai/providers/compare/asr-v0.1.7...asr-v0.1.8) (2026-12-30)


### Bug Fixes

* **kb10,memory,search-index,asr,llm-ocr:** remediate Wave 7 security, cross-tenant ACL, and reliability audit findings ([#539](https://github.com/kicksideai/providers/issues/539)) ([9448516](https://github.com/kicksideai/providers/commit/9448516d11f3c11332092d9dcf2439033fa707b9))
* **mcp-client,openapi,kb10,kubernetes,code_execution,webscout,llm-ocr,asr:** keep released behaviour for existing installations ([#564](https://github.com/kicksideai/providers/issues/564)) ([c9849bd](https://github.com/kicksideai/providers/commit/c9849bde6ca9c1fc820be6441bd05593ba81166a))

## [0.1.7](https://github.com/kicksideai/providers/compare/asr-v0.1.6...asr-v0.1.7) (2026-12-24)


### Bug Fixes

* **asr:** say when no transcriber is available ([#391](https://github.com/kicksideai/providers/issues/391)) ([d629837](https://github.com/kicksideai/providers/commit/d629837f55f217dd613376cc277535c204e8d128))

## [0.1.6](https://github.com/kicksideai/providers/compare/asr-v0.1.5...asr-v0.1.6) (2026-12-22)


### Bug Fixes

* each module's description says what a person can do with it ([#381](https://github.com/kicksideai/providers/issues/381)) ([efd8d9b](https://github.com/kicksideai/providers/commit/efd8d9b7fd1554d77891a110b2b9c68829f13b9c))

## [0.1.5](https://github.com/kicksideai/providers/compare/asr-v0.1.4...asr-v0.1.5) (2026-11-19)


### Bug Fixes

* trim text without pattern backtracking ([#134](https://github.com/kicksideai/providers/issues/134)) ([c8189a8](https://github.com/kicksideai/providers/commit/c8189a834b10bee5832d9c67fbe32d12c0c2acad))

## [0.1.4](https://github.com/kicksideai/providers/compare/asr-v0.1.3...asr-v0.1.4) (2026-11-06)


### Features

* **memory:** typed long-term memory configured by the Memory trait ([#53](https://github.com/kicksideai/providers/issues/53)) ([9e5d646](https://github.com/kicksideai/providers/commit/9e5d6468593148ab57ae1b7bfe856b518aaec16f))

## 0.1.1 (2026-10-08)

- fix: bind Security in provider hosts and inspect supplied configs (88d42b29)
- chore: refresh locks to latest published dependencies (61715074)
- Add selectable module access policies and native scope tests (5ae4742d)
- test: declare local siblings and refresh provider harness dependencies (38657c34)
- test(asr): prove video transcript retry and metadata clearing (2a41e684)

## 0.1.0

Current published Hub version.
