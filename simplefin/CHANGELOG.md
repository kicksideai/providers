# Changelog

## [0.1.34](https://github.com/kicksideai/providers/compare/simplefin-v0.1.33...simplefin-v0.1.34) (2027-01-01)


### Bug Fixes

* **discord,slack,telegram:** run updated connection code without a restart ([#591](https://github.com/kicksideai/providers/issues/591)) ([079e436](https://github.com/kicksideai/providers/commit/079e43652131382feba964ef06951705784e1f06))

## [0.1.33](https://github.com/kicksideai/providers/compare/simplefin-v0.1.32...simplefin-v0.1.33) (2026-12-30)


### Bug Fixes

* **providers:** keep module access as released, so an update leaves member credentials valid ([#570](https://github.com/kicksideai/providers/issues/570)) ([d86d22e](https://github.com/kicksideai/providers/commit/d86d22e531b30909cd92ce566055b45abe574aad))

## [0.1.32](https://github.com/kicksideai/providers/compare/simplefin-v0.1.31...simplefin-v0.1.32) (2026-12-30)


### Bug Fixes

* **atlassian,gitlab,github,hubspot,salesforce,box,dropbox,fireflies,phantombuster:** connect to the addresses the installation declares ([#563](https://github.com/kicksideai/providers/issues/563)) ([06f7d09](https://github.com/kicksideai/providers/commit/06f7d098f12f5959ee70479846e99474e7501802))
* **bitbucket,linear,simplefin:** keep released behaviour for existing installations ([#567](https://github.com/kicksideai/providers/issues/567)) ([388d1a9](https://github.com/kicksideai/providers/commit/388d1a9fe9d3fe967ca52571f7ce13bc24631b41))
* **google,slack,notion,stripe,github,atlassian,simplefin,discord:** list every synced item before cleanup ([#557](https://github.com/kicksideai/providers/issues/557)) ([3c5a216](https://github.com/kicksideai/providers/commit/3c5a216c2391e8dbee7e30ef3b5ea9983d5f9df0))
* **simplefin,fireflies,phantombuster,box,dropbox,salesforce,bitbucket:** remediate Waves 4–5 security and contract audit findings ([#531](https://github.com/kicksideai/providers/issues/531)) ([9170499](https://github.com/kicksideai/providers/commit/9170499a5dd0c3949b34d5fd0a6eb1b0cccd66f2))

## [0.1.31](https://github.com/kicksideai/providers/compare/simplefin-v0.1.30...simplefin-v0.1.31) (2026-12-28)


### Bug Fixes

* resolve kb10 and simplefin UI audit defects ([#509](https://github.com/kicksideai/providers/issues/509)) ([c87ec31](https://github.com/kicksideai/providers/commit/c87ec316b7697d6fc15bc03305c890d5e69f4026))

## [0.1.30](https://github.com/kicksideai/providers/compare/simplefin-v0.1.29...simplefin-v0.1.30) (2026-12-26)


### Bug Fixes

* **simplefin:** date a charge the bank has not posted by its purchase ([#505](https://github.com/kicksideai/providers/issues/505)) ([294b3be](https://github.com/kicksideai/providers/commit/294b3bea20e7bd947b7b37570d18b18f54d4ea37))

## [0.1.29](https://github.com/kicksideai/providers/compare/simplefin-v0.1.28...simplefin-v0.1.29) (2026-12-25)


### Bug Fixes

* **providers:** restore canonical host defaults on ns.requirement entries for backward-compatible installation ([#486](https://github.com/kicksideai/providers/issues/486)) ([9f6760b](https://github.com/kicksideai/providers/commit/9f6760b32e75a4b4f53fa9fc8a32cec36a252533))

## [0.1.28](https://github.com/kicksideai/providers/compare/simplefin-v0.1.27...simplefin-v0.1.28) (2026-12-25)


### Bug Fixes

* **providers:** remove hardcoded app targets/defaults, redact 5xx responses, and preserve Telegram polling errors ([#484](https://github.com/kicksideai/providers/issues/484)) ([ed196ab](https://github.com/kicksideai/providers/commit/ed196ab628b81b5338715e7a145547da08e03eda))

## [0.1.27](https://github.com/kicksideai/providers/compare/simplefin-v0.1.26...simplefin-v0.1.27) (2026-12-25)


### Features

* **connections:** finish Kubernetes connection, unify bespoke connect UIs, and migrate all provider icons to offline tabler glyphs ([#473](https://github.com/kicksideai/providers/issues/473)) ([897238a](https://github.com/kicksideai/providers/commit/897238ab48905d2474cb17ae1b090c5611578b78))

## [0.1.26](https://github.com/kicksideai/providers/compare/simplefin-v0.1.25...simplefin-v0.1.26) (2026-12-25)


### Features

* **connections:** polish setup forms and mark technical schema fields advanced ([#465](https://github.com/kicksideai/providers/issues/465)) ([9cf3163](https://github.com/kicksideai/providers/commit/9cf3163d79cacccb187197302aa97dbc010b7ee1))


### Bug Fixes

* **providers:** restrict secret settings reads, require HTTPS endpoints, and extend secret contract tests ([#466](https://github.com/kicksideai/providers/issues/466)) ([4462f3f](https://github.com/kicksideai/providers/commit/4462f3ff93c56d4a0faebb58c12b5e02362f62b1))
* **simplefin,webscout,mcp-client:** add outbound private-address deny policies and request bounds ([#460](https://github.com/kicksideai/providers/issues/460)) ([d2e9a90](https://github.com/kicksideai/providers/commit/d2e9a90490e54ea58544db29ae286061c9b0cf60))

## [0.1.25](https://github.com/kicksideai/providers/compare/simplefin-v0.1.24...simplefin-v0.1.25) (2026-12-22)


### Bug Fixes

* each module's description says what a person can do with it ([#381](https://github.com/kicksideai/providers/issues/381)) ([efd8d9b](https://github.com/kicksideai/providers/commit/efd8d9b7fd1554d77891a110b2b9c68829f13b9c))

## [0.1.24](https://github.com/kicksideai/providers/compare/simplefin-v0.1.23...simplefin-v0.1.24) (2026-12-20)


### Bug Fixes

* **simplefin:** refusals name the bridge status without echoing the response body ([#345](https://github.com/kicksideai/providers/issues/345)) ([5437bd2](https://github.com/kicksideai/providers/commit/5437bd2b2c6ea9d789347248021d85f90254a794))

## [0.1.23](https://github.com/kicksideai/providers/compare/simplefin-v0.1.22...simplefin-v0.1.23) (2026-12-12)


### Bug Fixes

* keep credentials out of provider failure reports ([#305](https://github.com/kicksideai/providers/issues/305)) ([6edfba3](https://github.com/kicksideai/providers/commit/6edfba305b11ce110744c030a3629d3a7de8ff8d))

## [0.1.22](https://github.com/kicksideai/providers/compare/simplefin-v0.1.21...simplefin-v0.1.22) (2026-11-28)


### Bug Fixes

* **ui:** adopt SDK 0.0.71 lifecycle helpers ([#122](https://github.com/kicksideai/providers/issues/122)) ([ff78052](https://github.com/kicksideai/providers/commit/ff78052d535c03ba6be92979f1792f475724b8e0))

## [0.1.21](https://github.com/kicksideai/providers/compare/simplefin-v0.1.20...simplefin-v0.1.21) (2026-11-19)


### Bug Fixes

* require compatible encrypted provider dependencies ([#173](https://github.com/kicksideai/providers/issues/173)) ([508276b](https://github.com/kicksideai/providers/commit/508276b3183236b644609b48eae680e671fa6b89))

## [0.1.20](https://github.com/kicksideai/providers/compare/simplefin-v0.1.19...simplefin-v0.1.20) (2026-11-18)


### Bug Fixes

* declare encrypted provider credentials and trusted runtime access ([#105](https://github.com/kicksideai/providers/issues/105)) ([42cab0e](https://github.com/kicksideai/providers/commit/42cab0e6f4ddd00da4d56e3d2ab48b18cabe41ba))

## [0.1.19](https://github.com/kicksideai/providers/compare/simplefin-v0.1.18...simplefin-v0.1.19) (2026-11-17)


### Bug Fixes

* preserve web component host contracts and eager bundles ([#73](https://github.com/kicksideai/providers/issues/73)) ([1a81d7c](https://github.com/kicksideai/providers/commit/1a81d7cfc40dc9b85e44705f3cf0e5ae4acde29a))

## [0.1.18](https://github.com/kicksideai/providers/compare/simplefin-v0.1.17...simplefin-v0.1.18) (2026-11-10)


### Bug Fixes

* rebuild packages without baked default bindings ([#86](https://github.com/kicksideai/providers/issues/86)) ([9aa1692](https://github.com/kicksideai/providers/commit/9aa1692de34f52ccbeedc6e8630907867e831b70))

## [0.1.17](https://github.com/kicksideai/providers/compare/simplefin-v0.1.16...simplefin-v0.1.17) (2026-11-06)


### Features

* **memory:** typed long-term memory configured by the Memory trait ([#53](https://github.com/kicksideai/providers/issues/53)) ([9e5d646](https://github.com/kicksideai/providers/commit/9e5d6468593148ab57ae1b7bfe856b518aaec16f))

## [0.1.16](https://github.com/kicksideai/providers/compare/simplefin-v0.1.15...simplefin-v0.1.16) (2026-11-04)


### Bug Fixes

* **mcp-client:** show the MCP icon on OAuth connections ([ac820ae](https://github.com/kicksideai/providers/commit/ac820ae648f2a7cb1f1d8f90045aea937ba538f3))

## [0.1.15](https://github.com/kicksideai/providers/compare/simplefin-v0.1.14...simplefin-v0.1.15) (2026-10-24)


### Bug Fixes

* **providers:** declare Connection capability floors ([#45](https://github.com/kicksideai/providers/issues/45)) ([84c3562](https://github.com/kicksideai/providers/commit/84c3562b06d6c4fe18b2a43be7eac01fab32b814))

## 0.1.14 (2026-10-17)

- Declare registry entry requirements with value_kind and default bindings.

## 0.1.9 (2026-10-09)

- Honor connection capacity at canonical provider transports (7c19888b)

## 0.1.8 (2026-10-08)

- fix: bound agent tool results and derive model checkpoint budgets (ff050198)
- chore: refresh locks to latest published dependencies (8f6ec35e)
- fix: bind Security in provider hosts and inspect supplied configs (88d42b29)
- build: rebuild bundles from source (1696370e)
- chore: refresh locks to latest published dependencies (61715074)
- Add selectable module access policies and native scope tests (5ae4742d)
- test: declare local siblings and refresh provider harness dependencies (38657c34)
- fix(release): retain published provider snapshot metadata and locks (b70f940e)
- test(simplefin): prove setup credentials and normalized source delivery (e7513d39)

## 0.1.7

Current published Hub version.

## 0.1.6

Current published Hub version.
