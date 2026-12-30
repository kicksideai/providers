# Changelog

## [0.1.36](https://github.com/kicksideai/providers/compare/llm-ocr-v0.1.35...llm-ocr-v0.1.36) (2026-12-30)


### Bug Fixes

* **kb10,memory,search-index,asr,llm-ocr:** remediate Wave 7 security, cross-tenant ACL, and reliability audit findings ([#539](https://github.com/kicksideai/providers/issues/539)) ([9448516](https://github.com/kicksideai/providers/commit/9448516d11f3c11332092d9dcf2439033fa707b9))
* **mcp-client,openapi,kb10,kubernetes,code_execution,webscout,llm-ocr,asr:** keep released behaviour for existing installations ([#564](https://github.com/kicksideai/providers/issues/564)) ([c9849bd](https://github.com/kicksideai/providers/commit/c9849bde6ca9c1fc820be6441bd05593ba81166a))

## [0.1.35](https://github.com/kicksideai/providers/compare/llm-ocr-v0.1.34...llm-ocr-v0.1.35) (2026-12-24)


### Bug Fixes

* **modules:** ship user-facing Hub READMEs and add contract guard ([#435](https://github.com/kicksideai/providers/issues/435)) ([60246b1](https://github.com/kicksideai/providers/commit/60246b1ffd74bf9c6157bf0cf197a7cb9e84e985))

## [0.1.34](https://github.com/kicksideai/providers/compare/llm-ocr-v0.1.33...llm-ocr-v0.1.34) (2026-12-23)


### Bug Fixes

* **llm-ocr:** keep uploads when no model is configured and report model_missing ([#418](https://github.com/kicksideai/providers/issues/418)) ([4edab05](https://github.com/kicksideai/providers/commit/4edab053d0fe0626647a51517d39955176d1fef5))

## [0.1.33](https://github.com/kicksideai/providers/compare/llm-ocr-v0.1.32...llm-ocr-v0.1.33) (2026-12-22)


### Bug Fixes

* each module's description says what a person can do with it ([#381](https://github.com/kicksideai/providers/issues/381)) ([efd8d9b](https://github.com/kicksideai/providers/commit/efd8d9b7fd1554d77891a110b2b9c68829f13b9c))

## [0.1.32](https://github.com/kicksideai/providers/compare/llm-ocr-v0.1.31...llm-ocr-v0.1.32) (2026-12-21)


### Bug Fixes

* **llm-ocr:** an unavailable model and an unrendered page are named by code ([#376](https://github.com/kicksideai/providers/issues/376)) ([44c65af](https://github.com/kicksideai/providers/commit/44c65af0d5debfae0e7b8d80d8aa0018778616d5))

## [0.1.31](https://github.com/kicksideai/providers/compare/llm-ocr-v0.1.30...llm-ocr-v0.1.31) (2026-12-20)


### Bug Fixes

* **llm-ocr:** hold an uploaded image to the page image budget ([#351](https://github.com/kicksideai/providers/issues/351)) ([3d4e1d3](https://github.com/kicksideai/providers/commit/3d4e1d3e6dbe55e49bfff511465901a1d0067558))

## [0.1.30](https://github.com/kicksideai/providers/compare/llm-ocr-v0.1.29...llm-ocr-v0.1.30) (2026-11-28)


### Bug Fixes

* **llm-ocr:** report only committed page outcomes after a checkpoint failure ([#255](https://github.com/kicksideai/providers/issues/255)) ([ae18e64](https://github.com/kicksideai/providers/commit/ae18e645772a2db0844e4b7513d73b690b1487a3))

## [0.1.29](https://github.com/kicksideai/providers/compare/llm-ocr-v0.1.28...llm-ocr-v0.1.29) (2026-11-26)


### Bug Fixes

* **llm-ocr:** preserve page image errors and avoid resending invalid PDFs ([#250](https://github.com/kicksideai/providers/issues/250)) ([77e0df9](https://github.com/kicksideai/providers/commit/77e0df943d3aff2dfdbee9fefdf44f58c548cda8))

## [0.1.28](https://github.com/kicksideai/providers/compare/llm-ocr-v0.1.26...llm-ocr-v0.1.28) (2026-11-25)


### Bug Fixes

* **llm-ocr:** leave sampling to the configured model ([#246](https://github.com/kicksideai/providers/issues/246)) ([e473ce9](https://github.com/kicksideai/providers/commit/e473ce98fbf613ca7d5529a545ef3ec1fbc5fbe3))

## [0.1.26](https://github.com/kicksideai/providers/compare/llm-ocr-v0.1.25...llm-ocr-v0.1.26) (2026-11-19)


### Bug Fixes

* **llm-ocr:** report batch progress through the Jobs heartbeat API ([#109](https://github.com/kicksideai/providers/issues/109)) ([6c37a35](https://github.com/kicksideai/providers/commit/6c37a352dcfb1a88143697819c1db40f7abcfb24))

## [0.1.25](https://github.com/kicksideai/providers/compare/llm-ocr-v0.1.24...llm-ocr-v0.1.25) (2026-11-19)


### Bug Fixes

* trim text without pattern backtracking ([#134](https://github.com/kicksideai/providers/issues/134)) ([c8189a8](https://github.com/kicksideai/providers/commit/c8189a834b10bee5832d9c67fbe32d12c0c2acad))

## [0.1.24](https://github.com/kicksideai/providers/compare/llm-ocr-v0.1.23...llm-ocr-v0.1.24) (2026-11-18)


### Bug Fixes

* **llm-ocr:** report the output tail when a reply stops at the limit ([#117](https://github.com/kicksideai/providers/issues/117)) ([0722d45](https://github.com/kicksideai/providers/commit/0722d454f4701fc6f5d326b8b714fd8292d02422))
* **llm-ocr:** require Uploads page helpers at install time ([#136](https://github.com/kicksideai/providers/issues/136)) ([2039746](https://github.com/kicksideai/providers/commit/203974696cbc9d54b849ba1afa369052343cae03))
* treat unknown model limits and dimensions as unknown ([#129](https://github.com/kicksideai/providers/issues/129)) ([22a9929](https://github.com/kicksideai/providers/commit/22a99290b75fb619b81402cddcff89bffae3d13c))

## [0.1.23](https://github.com/kicksideai/providers/compare/llm-ocr-v0.1.22...llm-ocr-v0.1.23) (2026-11-15)


### Bug Fixes

* **llm-ocr:** fail the stage when the model backend is unavailable ([#114](https://github.com/kicksideai/providers/issues/114)) ([f8f7c72](https://github.com/kicksideai/providers/commit/f8f7c727d7296dd8d9ca8bf104ea232abe442ab7))

## [0.1.22](https://github.com/kicksideai/providers/compare/llm-ocr-v0.1.21...llm-ocr-v0.1.22) (2026-11-14)


### Bug Fixes

* **llm-ocr:** shape requests from each model card once per stage ([#108](https://github.com/kicksideai/providers/issues/108)) ([f9df861](https://github.com/kicksideai/providers/commit/f9df8615c376c5dcd76ce4bb76cdddd1badf0d68))

## [0.1.21](https://github.com/kicksideai/providers/compare/llm-ocr-v0.1.20...llm-ocr-v0.1.21) (2026-11-14)


### Bug Fixes

* **llm-ocr:** report failed pages as outcomes instead of failing the stage ([#106](https://github.com/kicksideai/providers/issues/106)) ([282fd7a](https://github.com/kicksideai/providers/commit/282fd7a31ed5f4915d48bfa53337f4e23352b366))

## [0.1.20](https://github.com/kicksideai/providers/compare/llm-ocr-v0.1.19...llm-ocr-v0.1.20) (2026-11-13)


### Features

* **llm-ocr:** apply the uploads page selection when choosing pages to transcribe ([#101](https://github.com/kicksideai/providers/issues/101)) ([b7ef8c3](https://github.com/kicksideai/providers/commit/b7ef8c3fe9b24121ff0eddc63e71aca594eccd58))

## [0.1.19](https://github.com/kicksideai/providers/compare/llm-ocr-v0.1.18...llm-ocr-v0.1.19) (2026-11-12)


### Bug Fixes

* **llm-ocr:** fail a page whose transcription stops at the token limit ([#93](https://github.com/kicksideai/providers/issues/93)) ([281f362](https://github.com/kicksideai/providers/commit/281f3627defb04e64da79efb0bdde634b73a3dd7))
* **llm-ocr:** give the model an explicit reply for a page without text ([#94](https://github.com/kicksideai/providers/issues/94)) ([1288add](https://github.com/kicksideai/providers/commit/1288add1284d3c32b8391dc7353b7a775103bc00))

## [0.1.18](https://github.com/kicksideai/providers/compare/llm-ocr-v0.1.17...llm-ocr-v0.1.18) (2026-11-10)


### Bug Fixes

* **llm-ocr:** leave the page call timeout to the model provider ([#89](https://github.com/kicksideai/providers/issues/89)) ([dfa596c](https://github.com/kicksideai/providers/commit/dfa596ceaa01b4a3234a082c4f752c56e7085e5e))

## [0.1.17](https://github.com/kicksideai/providers/compare/llm-ocr-v0.1.16...llm-ocr-v0.1.17) (2026-11-10)


### Bug Fixes

* **llm-ocr:** preserve page markers and mixed text layers ([#84](https://github.com/kicksideai/providers/issues/84)) ([8095439](https://github.com/kicksideai/providers/commit/8095439b8b80643200490dbee3029d695fb6fd7e))

## [0.1.16](https://github.com/kicksideai/providers/compare/llm-ocr-v0.1.15...llm-ocr-v0.1.16) (2026-11-06)


### Features

* **memory:** typed long-term memory configured by the Memory trait ([#53](https://github.com/kicksideai/providers/issues/53)) ([9e5d646](https://github.com/kicksideai/providers/commit/9e5d6468593148ab57ae1b7bfe856b518aaec16f))

## [0.1.15](https://github.com/kicksideai/providers/compare/llm-ocr-v0.1.14...llm-ocr-v0.1.15) (2026-10-28)


### Bug Fixes

* **llm-ocr:** select vision models with the shared picker ([#51](https://github.com/kicksideai/providers/issues/51)) ([e483adc](https://github.com/kicksideai/providers/commit/e483adc7f8e83ec14082d369bd276ac000d36091))

## [0.1.14](https://github.com/kicksideai/providers/compare/llm-ocr-v0.1.13...llm-ocr-v0.1.14) (2026-10-23)


### Bug Fixes

* **llm-ocr:** report stable error codes and keep provider text private ([d6bd36b](https://github.com/kicksideai/providers/commit/d6bd36b436f9e590a5590b3cb558c823e45301ae))
* **llm-ocr:** report stable error codes and keep provider text private ([e228bc3](https://github.com/kicksideai/providers/commit/e228bc34f46a536b62ac9d970a73823ada0fe6c9))

## 0.1.11 (2026-10-08)

- fix: bind Security in provider hosts and inspect supplied configs (88d42b29)
- chore: refresh locks to latest published dependencies (61715074)
- Add selectable module access policies and native scope tests (5ae4742d)
- test: declare local siblings and refresh provider harness dependencies (38657c34)
- fix(release): retain published provider snapshot metadata and locks (b70f940e)
- test(llm-ocr): prove parameterized image recognition and retry (abe94f0f)

## 0.1.10

Current published Hub version.

## 0.1.9

Current published Hub version.
