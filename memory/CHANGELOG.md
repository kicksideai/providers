# Changelog

## [0.1.36](https://github.com/kicksideai/providers/compare/memory-v0.1.35...memory-v0.1.36) (2026-12-30)


### Bug Fixes

* **kb10,memory,search-index,asr,llm-ocr:** remediate Wave 7 security, cross-tenant ACL, and reliability audit findings ([#539](https://github.com/kicksideai/providers/issues/539)) ([9448516](https://github.com/kicksideai/providers/commit/9448516d11f3c11332092d9dcf2439033fa707b9))

## [0.1.35](https://github.com/kicksideai/providers/compare/memory-v0.1.34...memory-v0.1.35) (2026-12-26)


### Bug Fixes

* **providers:** redact 5xx HTTP errors, declare resource value_kind/private metadata, and enforce repo contract guards ([#488](https://github.com/kicksideai/providers/issues/488)) ([415736c](https://github.com/kicksideai/providers/commit/415736cd256c24129ea0f0d0093bbe2b7e233fc0))

## [0.1.34](https://github.com/kicksideai/providers/compare/memory-v0.1.33...memory-v0.1.34) (2026-12-25)


### Bug Fixes

* **providers:** restore canonical host defaults on ns.requirement entries for backward-compatible installation ([#486](https://github.com/kicksideai/providers/issues/486)) ([9f6760b](https://github.com/kicksideai/providers/commit/9f6760b32e75a4b4f53fa9fc8a32cec36a252533))

## [0.1.33](https://github.com/kicksideai/providers/compare/memory-v0.1.32...memory-v0.1.33) (2026-12-25)


### Bug Fixes

* **providers:** remove hardcoded app targets/defaults, redact 5xx responses, and preserve Telegram polling errors ([#484](https://github.com/kicksideai/providers/issues/484)) ([ed196ab](https://github.com/kicksideai/providers/commit/ed196ab628b81b5338715e7a145547da08e03eda))

## [0.1.32](https://github.com/kicksideai/providers/compare/memory-v0.1.31...memory-v0.1.32) (2026-12-24)


### Features

* **memory:** ask before forget tools run ([#368](https://github.com/kicksideai/providers/issues/368)) ([b3f6f2c](https://github.com/kicksideai/providers/commit/b3f6f2cda6f832fec814e1815486cd506d9db607))

## [0.1.31](https://github.com/kicksideai/providers/compare/memory-v0.1.30...memory-v0.1.31) (2026-12-24)


### Bug Fixes

* **modules:** ship user-facing Hub READMEs and add contract guard ([#435](https://github.com/kicksideai/providers/issues/435)) ([60246b1](https://github.com/kicksideai/providers/commit/60246b1ffd74bf9c6157bf0cf197a7cb9e84e985))

## [0.1.30](https://github.com/kicksideai/providers/compare/memory-v0.1.29...memory-v0.1.30) (2026-12-22)


### Bug Fixes

* each module's description says what a person can do with it ([#381](https://github.com/kicksideai/providers/issues/381)) ([efd8d9b](https://github.com/kicksideai/providers/commit/efd8d9b7fd1554d77891a110b2b9c68829f13b9c))

## [0.1.29](https://github.com/kicksideai/providers/compare/memory-v0.1.28...memory-v0.1.29) (2026-12-17)


### Bug Fixes

* **memory:** drop extraction items whose key names another kind ([#330](https://github.com/kicksideai/providers/issues/330)) ([b1bd961](https://github.com/kicksideai/providers/commit/b1bd961085e5594c22cc9c2294d0474a83bf7447))

## [0.1.28](https://github.com/kicksideai/providers/compare/memory-v0.1.27...memory-v0.1.28) (2026-12-08)


### Bug Fixes

* **memory:** wait for ledger projection coverage ([#281](https://github.com/kicksideai/providers/issues/281)) ([7403eb1](https://github.com/kicksideai/providers/commit/7403eb1c3cd90eda93353e6357a59e3b8db18543))

## [0.1.27](https://github.com/kicksideai/providers/compare/memory-v0.1.26...memory-v0.1.27) (2026-12-07)


### Bug Fixes

* **memory:** preserve durable run authority after setup ([#282](https://github.com/kicksideai/providers/issues/282)) ([7deba4e](https://github.com/kicksideai/providers/commit/7deba4ef41f18db107ce46dc8fb7ca4505f759c8))

## [0.1.26](https://github.com/kicksideai/providers/compare/memory-v0.1.25...memory-v0.1.26) (2026-11-28)


### Bug Fixes

* **ui:** adopt SDK 0.0.71 lifecycle helpers ([#122](https://github.com/kicksideai/providers/issues/122)) ([ff78052](https://github.com/kicksideai/providers/commit/ff78052d535c03ba6be92979f1792f475724b8e0))

## [0.1.25](https://github.com/kicksideai/providers/compare/memory-v0.1.24...memory-v0.1.25) (2026-11-28)


### Bug Fixes

* **llm-ocr:** preserve page image errors and avoid resending invalid PDFs ([#250](https://github.com/kicksideai/providers/issues/250)) ([77e0df9](https://github.com/kicksideai/providers/commit/77e0df943d3aff2dfdbee9fefdf44f58c548cda8))

## [0.1.24](https://github.com/kicksideai/providers/compare/memory-v0.1.23...memory-v0.1.24) (2026-11-19)


### Bug Fixes

* trim text without pattern backtracking ([#134](https://github.com/kicksideai/providers/issues/134)) ([c8189a8](https://github.com/kicksideai/providers/commit/c8189a834b10bee5832d9c67fbe32d12c0c2acad))

## [0.1.23](https://github.com/kicksideai/providers/compare/memory-v0.1.22...memory-v0.1.23) (2026-11-18)


### Bug Fixes

* **test:** drive wippy/session 0.7.0 through its public context ([#125](https://github.com/kicksideai/providers/issues/125)) ([c0653aa](https://github.com/kicksideai/providers/commit/c0653aa3c81d6bfe31517b0c6c77a186234b3d54))
* treat unknown model limits and dimensions as unknown ([#129](https://github.com/kicksideai/providers/issues/129)) ([22a9929](https://github.com/kicksideai/providers/commit/22a99290b75fb619b81402cddcff89bffae3d13c))

## [0.1.22](https://github.com/kicksideai/providers/compare/memory-v0.1.21...memory-v0.1.22) (2026-11-17)


### Bug Fixes

* preserve web component host contracts and eager bundles ([#73](https://github.com/kicksideai/providers/issues/73)) ([1a81d7c](https://github.com/kicksideai/providers/commit/1a81d7cfc40dc9b85e44705f3cf0e5ae4acde29a))

## [0.1.21](https://github.com/kicksideai/providers/compare/memory-v0.1.20...memory-v0.1.21) (2026-11-15)


### Bug Fixes

* resolve messaging credentials inside provider workers ([#104](https://github.com/kicksideai/providers/issues/104)) ([fadff22](https://github.com/kicksideai/providers/commit/fadff22fd2b817fd75c79a7a3a5cc5877659449f))

## [0.1.20](https://github.com/kicksideai/providers/compare/memory-v0.1.19...memory-v0.1.20) (2026-11-10)


### Bug Fixes

* **memory:** use portable model schemas and remove owned storage on uninstall ([#88](https://github.com/kicksideai/providers/issues/88)) ([cd7aab5](https://github.com/kicksideai/providers/commit/cd7aab5ef8887970ac528260d9c55c62ca392353))

## [0.1.19](https://github.com/kicksideai/providers/compare/memory-v0.1.18...memory-v0.1.19) (2026-11-10)


### Bug Fixes

* rebuild packages without baked default bindings ([#86](https://github.com/kicksideai/providers/issues/86)) ([9aa1692](https://github.com/kicksideai/providers/commit/9aa1692de34f52ccbeedc6e8630907867e831b70))

## [0.1.18](https://github.com/kicksideai/providers/compare/memory-v0.1.17...memory-v0.1.18) (2026-11-08)


### Bug Fixes

* **memory:** show readable details and concise failures ([#78](https://github.com/kicksideai/providers/issues/78)) ([d66ef42](https://github.com/kicksideai/providers/commit/d66ef42c0e092aedc78b8d30a5dbd92a216711be))

## [0.1.17](https://github.com/kicksideai/providers/compare/memory-v0.1.16...memory-v0.1.17) (2026-11-07)


### Bug Fixes

* **memory:** size extraction per-statement allowance to the model output limit ([#71](https://github.com/kicksideai/providers/issues/71)) ([947d878](https://github.com/kicksideai/providers/commit/947d878642d1fcba34766dbeb8af8b72b0f0a35d))

## [0.1.16](https://github.com/kicksideai/providers/compare/memory-v0.1.15...memory-v0.1.16) (2026-11-06)


### Features

* **memory:** typed long-term memory configured by the Memory trait ([#53](https://github.com/kicksideai/providers/issues/53)) ([9e5d646](https://github.com/kicksideai/providers/commit/9e5d6468593148ab57ae1b7bfe856b518aaec16f))

## [0.1.15](https://github.com/kicksideai/providers/compare/memory-v0.1.14...memory-v0.1.15) (2026-10-27)


### Bug Fixes

* **memory:** provide opt-in typed storage in the existing Memory package ([bc36885](https://github.com/kicksideai/providers/commit/bc3688586bfb8f23e53bd3c3af5f50665c89a3f6))
* **memory:** retain outgoing conversation during agent handoffs ([955af14](https://github.com/kicksideai/providers/commit/955af149d1c03b12b5b4e17247100409ab3609f8))

## [0.1.14](https://github.com/kicksideai/providers/compare/memory-v0.1.13...memory-v0.1.14) (2026-10-24)


### Features

* **memory-kb:** add an opt-in typed memory driver ([#26](https://github.com/kicksideai/providers/issues/26)) ([e7761e5](https://github.com/kicksideai/providers/commit/e7761e57a0912afdcba3ad5ba0fe0791f9d8d148))


### Bug Fixes

* **memory:** admit configured members to Memory capabilities ([#43](https://github.com/kicksideai/providers/issues/43)) ([a50af1c](https://github.com/kicksideai/providers/commit/a50af1cd0fda65c6220d509f4d6aaeed2d14c224))

## 0.1.11 (2026-10-08)

- fix: preserve native result bounds and refresh selected model limits (b9dc370d)
- fix: bound agent tool results and derive model checkpoint budgets (ff050198)
- chore: refresh locks to latest published dependencies (8f6ec35e)
- build: rebuild bundles from source (1696370e)
- chore: refresh locks to latest published dependencies (61715074)
- Add selectable module access policies and native scope tests (5ae4742d)
- test: declare local siblings and refresh provider harness dependencies (38657c34)
- fix(release): retain published provider snapshot metadata and locks (b70f940e)

## 0.1.10

Current published Hub version.

## 0.0.0

Initial release baseline.
