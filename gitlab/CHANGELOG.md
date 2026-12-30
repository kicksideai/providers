# Changelog

## [0.1.20](https://github.com/kicksideai/providers/compare/gitlab-v0.1.19...gitlab-v0.1.20) (2026-12-30)


### Bug Fixes

* **providers:** keep module access as released, so an update leaves member credentials valid ([#570](https://github.com/kicksideai/providers/issues/570)) ([d86d22e](https://github.com/kicksideai/providers/commit/d86d22e531b30909cd92ce566055b45abe574aad))

## [0.1.19](https://github.com/kicksideai/providers/compare/gitlab-v0.1.18...gitlab-v0.1.19) (2026-12-30)


### Bug Fixes

* **atlassian,gitlab,github,hubspot,salesforce,box,dropbox,fireflies,phantombuster:** connect to the addresses the installation declares ([#563](https://github.com/kicksideai/providers/issues/563)) ([06f7d09](https://github.com/kicksideai/providers/commit/06f7d098f12f5959ee70479846e99474e7501802))
* **github,gitlab,atlassian,linear:** remediate Wave 2 security, contract, and reliability audit findings ([#528](https://github.com/kicksideai/providers/issues/528)) ([32f85b3](https://github.com/kicksideai/providers/commit/32f85b3caacf7be63511ad1cbf3e1268d717fab7))

## [0.1.18](https://github.com/kicksideai/providers/compare/gitlab-v0.1.17...gitlab-v0.1.18) (2026-12-26)


### Bug Fixes

* **providers:** redact 5xx HTTP errors, declare resource value_kind/private metadata, and enforce repo contract guards ([#488](https://github.com/kicksideai/providers/issues/488)) ([415736c](https://github.com/kicksideai/providers/commit/415736cd256c24129ea0f0d0093bbe2b7e233fc0))

## [0.1.17](https://github.com/kicksideai/providers/compare/gitlab-v0.1.16...gitlab-v0.1.17) (2026-12-25)


### Features

* **connections:** finish Kubernetes connection, unify bespoke connect UIs, and migrate all provider icons to offline tabler glyphs ([#473](https://github.com/kicksideai/providers/issues/473)) ([897238a](https://github.com/kicksideai/providers/commit/897238ab48905d2474cb17ae1b090c5611578b78))

## [0.1.16](https://github.com/kicksideai/providers/compare/gitlab-v0.1.15...gitlab-v0.1.16) (2026-12-25)


### Features

* **connections:** polish setup forms and mark technical schema fields advanced ([#465](https://github.com/kicksideai/providers/issues/465)) ([9cf3163](https://github.com/kicksideai/providers/commit/9cf3163d79cacccb187197302aa97dbc010b7ee1))

## [0.1.15](https://github.com/kicksideai/providers/compare/gitlab-v0.1.14...gitlab-v0.1.15) (2026-12-24)


### Features

* **gitlab:** ask before write tools run ([#363](https://github.com/kicksideai/providers/issues/363)) ([d0dacc2](https://github.com/kicksideai/providers/commit/d0dacc283abe528a3552a4f9da9abe69136c1a42))

## [0.1.14](https://github.com/kicksideai/providers/compare/gitlab-v0.1.13...gitlab-v0.1.14) (2026-12-22)


### Bug Fixes

* **providers:** connections follow the sharing rights: View reads, Edit writes ([3c11eeb](https://github.com/kicksideai/providers/commit/3c11eeb1ed72d6d87097b9bab2716290b0768127))
* **providers:** Writing through a shared connection needs "Edit this item"; ask the owner of the connection. ([f8dc88f](https://github.com/kicksideai/providers/commit/f8dc88f4ce7fa0248efb8b55c93309a3aea1eeef))
* **providers:** Writing through a shared connection needs "Edit this item"; ask the owner of the connection. ([4189276](https://github.com/kicksideai/providers/commit/41892764c24d4e71697d22ec267407643dcb1baf))

## [0.1.13](https://github.com/kicksideai/providers/compare/gitlab-v0.1.12...gitlab-v0.1.13) (2026-12-22)


### Bug Fixes

* each module's description says what a person can do with it ([#381](https://github.com/kicksideai/providers/issues/381)) ([efd8d9b](https://github.com/kicksideai/providers/commit/efd8d9b7fd1554d77891a110b2b9c68829f13b9c))

## [0.1.12](https://github.com/kicksideai/providers/compare/gitlab-v0.1.11...gitlab-v0.1.12) (2026-12-12)


### Bug Fixes

* keep credentials out of provider failure reports ([#305](https://github.com/kicksideai/providers/issues/305)) ([6edfba3](https://github.com/kicksideai/providers/commit/6edfba305b11ce110744c030a3629d3a7de8ff8d))

## [0.1.11](https://github.com/kicksideai/providers/compare/gitlab-v0.1.10...gitlab-v0.1.11) (2026-11-19)


### Bug Fixes

* require compatible encrypted provider dependencies ([#173](https://github.com/kicksideai/providers/issues/173)) ([508276b](https://github.com/kicksideai/providers/commit/508276b3183236b644609b48eae680e671fa6b89))

## [0.1.10](https://github.com/kicksideai/providers/compare/gitlab-v0.1.9...gitlab-v0.1.10) (2026-11-19)


### Bug Fixes

* trim text without pattern backtracking ([#134](https://github.com/kicksideai/providers/issues/134)) ([c8189a8](https://github.com/kicksideai/providers/commit/c8189a834b10bee5832d9c67fbe32d12c0c2acad))

## [0.1.9](https://github.com/kicksideai/providers/compare/gitlab-v0.1.8...gitlab-v0.1.9) (2026-11-18)


### Bug Fixes

* declare encrypted provider credentials and trusted runtime access ([#105](https://github.com/kicksideai/providers/issues/105)) ([42cab0e](https://github.com/kicksideai/providers/commit/42cab0e6f4ddd00da4d56e3d2ab48b18cabe41ba))

## [0.1.8](https://github.com/kicksideai/providers/compare/gitlab-v0.1.7...gitlab-v0.1.8) (2026-11-06)


### Features

* **memory:** typed long-term memory configured by the Memory trait ([#53](https://github.com/kicksideai/providers/issues/53)) ([9e5d646](https://github.com/kicksideai/providers/commit/9e5d6468593148ab57ae1b7bfe856b518aaec16f))

## [0.1.7](https://github.com/kicksideai/providers/compare/gitlab-v0.1.6...gitlab-v0.1.7) (2026-10-20)


### Features

* add OAuth MCP connections and repository agent tools ([#9](https://github.com/kicksideai/providers/issues/9)) ([691e6c2](https://github.com/kicksideai/providers/commit/691e6c204b54f5087915308966b751ddc070361b))

## 0.1.4 (2026-10-08)

- fix: bind Security in provider hosts and inspect supplied configs (88d42b29)
- chore: refresh locks to latest published dependencies (61715074)
- Add selectable module access policies and native scope tests (5ae4742d)
- test: declare local siblings and refresh provider harness dependencies (38657c34)

## 0.1.3

Current published Hub version.
