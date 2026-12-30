# Changelog

## [0.1.43](https://github.com/kicksideai/providers/compare/github-v0.1.42...github-v0.1.43) (2026-12-30)


### Bug Fixes

* **providers:** keep module access as released, so an update leaves member credentials valid ([#570](https://github.com/kicksideai/providers/issues/570)) ([d86d22e](https://github.com/kicksideai/providers/commit/d86d22e531b30909cd92ce566055b45abe574aad))

## [0.1.42](https://github.com/kicksideai/providers/compare/github-v0.1.41...github-v0.1.42) (2026-12-30)


### Bug Fixes

* **atlassian,gitlab,github,hubspot,salesforce,box,dropbox,fireflies,phantombuster:** connect to the addresses the installation declares ([#563](https://github.com/kicksideai/providers/issues/563)) ([06f7d09](https://github.com/kicksideai/providers/commit/06f7d098f12f5959ee70479846e99474e7501802))
* **github,gitlab,atlassian,linear:** remediate Wave 2 security, contract, and reliability audit findings ([#528](https://github.com/kicksideai/providers/issues/528)) ([32f85b3](https://github.com/kicksideai/providers/commit/32f85b3caacf7be63511ad1cbf3e1268d717fab7))
* **google,slack,notion,stripe,github,atlassian,simplefin,discord:** list every synced item before cleanup ([#557](https://github.com/kicksideai/providers/issues/557)) ([3c5a216](https://github.com/kicksideai/providers/commit/3c5a216c2391e8dbee7e30ef3b5ea9983d5f9df0))

## [0.1.41](https://github.com/kicksideai/providers/compare/github-v0.1.40...github-v0.1.41) (2026-12-26)


### Bug Fixes

* **providers:** redact 5xx HTTP errors, declare resource value_kind/private metadata, and enforce repo contract guards ([#488](https://github.com/kicksideai/providers/issues/488)) ([415736c](https://github.com/kicksideai/providers/commit/415736cd256c24129ea0f0d0093bbe2b7e233fc0))
* **security:** resolve Scan [#2](https://github.com/kicksideai/providers/issues/2)A findings in webscout, teams, kubernetes, kb10, and OAuth env vars ([#494](https://github.com/kicksideai/providers/issues/494)) ([aaf6e38](https://github.com/kicksideai/providers/commit/aaf6e382256c8ea92de1a845ec7de79601a1a01e))

## [0.1.40](https://github.com/kicksideai/providers/compare/github-v0.1.39...github-v0.1.40) (2026-12-25)


### Features

* **connections:** finish Kubernetes connection, unify bespoke connect UIs, and migrate all provider icons to offline tabler glyphs ([#473](https://github.com/kicksideai/providers/issues/473)) ([897238a](https://github.com/kicksideai/providers/commit/897238ab48905d2474cb17ae1b090c5611578b78))

## [0.1.39](https://github.com/kicksideai/providers/compare/github-v0.1.38...github-v0.1.39) (2026-12-25)


### Features

* **connections:** polish setup forms and mark technical schema fields advanced ([#465](https://github.com/kicksideai/providers/issues/465)) ([9cf3163](https://github.com/kicksideai/providers/commit/9cf3163d79cacccb187197302aa97dbc010b7ee1))


### Bug Fixes

* **providers:** restrict secret settings reads, require HTTPS endpoints, and extend secret contract tests ([#466](https://github.com/kicksideai/providers/issues/466)) ([4462f3f](https://github.com/kicksideai/providers/commit/4462f3ff93c56d4a0faebb58c12b5e02362f62b1))

## [0.1.38](https://github.com/kicksideai/providers/compare/github-v0.1.37...github-v0.1.38) (2026-12-24)


### Features

* **github:** ask before write tools run ([#362](https://github.com/kicksideai/providers/issues/362)) ([ab652b1](https://github.com/kicksideai/providers/commit/ab652b14bb15e0bda659f44bbb101fc76d2101e7))


### Bug Fixes

* **ui:** severity text reads in both themes ([#377](https://github.com/kicksideai/providers/issues/377)) ([3abe7aa](https://github.com/kicksideai/providers/commit/3abe7aa72e366ebe12fb3086278622eb5b28b788))

## [0.1.37](https://github.com/kicksideai/providers/compare/github-v0.1.36...github-v0.1.37) (2026-12-23)


### Features

* **github:** add zero-trust external PR security review pipeline and block ([#416](https://github.com/kicksideai/providers/issues/416)) ([73b502c](https://github.com/kicksideai/providers/commit/73b502c293b56d451f329c1a93e0687b9513adc4))

## [0.1.36](https://github.com/kicksideai/providers/compare/github-v0.1.35...github-v0.1.36) (2026-12-22)


### Bug Fixes

* **providers:** connections follow the sharing rights: View reads, Edit writes ([3c11eeb](https://github.com/kicksideai/providers/commit/3c11eeb1ed72d6d87097b9bab2716290b0768127))
* **providers:** Writing through a shared connection needs "Edit this item"; ask the owner of the connection. ([f8dc88f](https://github.com/kicksideai/providers/commit/f8dc88f4ce7fa0248efb8b55c93309a3aea1eeef))
* **providers:** Writing through a shared connection needs "Edit this item"; ask the owner of the connection. ([4189276](https://github.com/kicksideai/providers/commit/41892764c24d4e71697d22ec267407643dcb1baf))

## [0.1.35](https://github.com/kicksideai/providers/compare/github-v0.1.34...github-v0.1.35) (2026-12-22)


### Bug Fixes

* each module's description says what a person can do with it ([#381](https://github.com/kicksideai/providers/issues/381)) ([efd8d9b](https://github.com/kicksideai/providers/commit/efd8d9b7fd1554d77891a110b2b9c68829f13b9c))

## [0.1.34](https://github.com/kicksideai/providers/compare/github-v0.1.33...github-v0.1.34) (2026-12-21)


### Bug Fixes

* **github:** the dark sign-in button takes the theme's primary ink ([#373](https://github.com/kicksideai/providers/issues/373)) ([df79fd3](https://github.com/kicksideai/providers/commit/df79fd3f7ad1c634374040abcd0c1055013362bf))

## [0.1.33](https://github.com/kicksideai/providers/compare/github-v0.1.32...github-v0.1.33) (2026-12-20)


### Bug Fixes

* **google, github, atlassian:** ask for a reconnect when the OAuth connection needs one ([#349](https://github.com/kicksideai/providers/issues/349)) ([b0a69d2](https://github.com/kicksideai/providers/commit/b0a69d20b4ba22044f6ad30a8783ddb32e116b03))

## [0.1.32](https://github.com/kicksideai/providers/compare/github-v0.1.31...github-v0.1.32) (2026-12-12)


### Bug Fixes

* keep credentials out of provider failure reports ([#305](https://github.com/kicksideai/providers/issues/305)) ([6edfba3](https://github.com/kicksideai/providers/commit/6edfba305b11ce110744c030a3629d3a7de8ff8d))

## [0.1.31](https://github.com/kicksideai/providers/compare/github-v0.1.30...github-v0.1.31) (2026-11-28)


### Bug Fixes

* **ui:** adopt SDK 0.0.71 lifecycle helpers ([#122](https://github.com/kicksideai/providers/issues/122)) ([ff78052](https://github.com/kicksideai/providers/commit/ff78052d535c03ba6be92979f1792f475724b8e0))

## [0.1.30](https://github.com/kicksideai/providers/compare/github-v0.1.29...github-v0.1.30) (2026-11-19)


### Bug Fixes

* require compatible encrypted provider dependencies ([#173](https://github.com/kicksideai/providers/issues/173)) ([508276b](https://github.com/kicksideai/providers/commit/508276b3183236b644609b48eae680e671fa6b89))

## [0.1.29](https://github.com/kicksideai/providers/compare/github-v0.1.28...github-v0.1.29) (2026-11-19)


### Bug Fixes

* trim text without pattern backtracking ([#134](https://github.com/kicksideai/providers/issues/134)) ([c8189a8](https://github.com/kicksideai/providers/commit/c8189a834b10bee5832d9c67fbe32d12c0c2acad))

## [0.1.28](https://github.com/kicksideai/providers/compare/github-v0.1.27...github-v0.1.28) (2026-11-18)


### Bug Fixes

* declare encrypted provider credentials and trusted runtime access ([#105](https://github.com/kicksideai/providers/issues/105)) ([42cab0e](https://github.com/kicksideai/providers/commit/42cab0e6f4ddd00da4d56e3d2ab48b18cabe41ba))

## [0.1.27](https://github.com/kicksideai/providers/compare/github-v0.1.26...github-v0.1.27) (2026-11-17)


### Bug Fixes

* preserve web component host contracts and eager bundles ([#73](https://github.com/kicksideai/providers/issues/73)) ([1a81d7c](https://github.com/kicksideai/providers/commit/1a81d7cfc40dc9b85e44705f3cf0e5ae4acde29a))

## [0.1.26](https://github.com/kicksideai/providers/compare/github-v0.1.25...github-v0.1.26) (2026-11-06)


### Features

* **memory:** typed long-term memory configured by the Memory trait ([#53](https://github.com/kicksideai/providers/issues/53)) ([9e5d646](https://github.com/kicksideai/providers/commit/9e5d6468593148ab57ae1b7bfe856b518aaec16f))

## [0.1.25](https://github.com/kicksideai/providers/compare/github-v0.1.24...github-v0.1.25) (2026-11-04)


### Bug Fixes

* **mcp-client:** show the MCP icon on OAuth connections ([ac820ae](https://github.com/kicksideai/providers/commit/ac820ae648f2a7cb1f1d8f90045aea937ba538f3))

## [0.1.24](https://github.com/kicksideai/providers/compare/github-v0.1.23...github-v0.1.24) (2026-10-24)


### Bug Fixes

* **providers:** declare Connection capability floors ([#45](https://github.com/kicksideai/providers/issues/45)) ([84c3562](https://github.com/kicksideai/providers/commit/84c3562b06d6c4fe18b2a43be7eac01fab32b814))

## [0.1.23](https://github.com/kicksideai/providers/compare/github-v0.1.22...github-v0.1.23) (2026-10-23)


### Bug Fixes

* **github:** refine live service fixture ([#40](https://github.com/kicksideai/providers/issues/40)) ([2fba053](https://github.com/kicksideai/providers/commit/2fba053b98f93cd3f978ad0d55385c49a97e41c2))

## [0.1.22](https://github.com/kicksideai/providers/compare/github-v0.1.21...github-v0.1.22) (2026-10-20)


### Features

* add OAuth MCP connections and repository agent tools ([#9](https://github.com/kicksideai/providers/issues/9)) ([691e6c2](https://github.com/kicksideai/providers/commit/691e6c204b54f5087915308966b751ddc070361b))

## 0.1.21 (2026-10-17)

- Refresh packaged module descriptions and documentation.

## 0.1.18 (2026-10-09)

- Honor connection capacity at canonical provider transports (7c19888b)

## 0.1.17 (2026-10-08)

- fix: bound agent tool results and derive model checkpoint budgets (ff050198)
- chore: refresh locks to latest published dependencies (8f6ec35e)
- fix: bind Security in provider hosts and inspect supplied configs (88d42b29)
- build: rebuild bundles from source (1696370e)
- chore: refresh locks to latest published dependencies (61715074)
- Add selectable module access policies and native scope tests (5ae4742d)
- test: declare local siblings and refresh provider harness dependencies (38657c34)
- fix(release): retain published provider snapshot metadata and locks (b70f940e)

## 0.1.16

Current published Hub version.

## 0.1.15

Current published Hub version.
