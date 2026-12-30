# Changelog

## [0.1.47](https://github.com/kicksideai/providers/compare/atlassian-v0.1.46...atlassian-v0.1.47) (2026-12-30)


### Bug Fixes

* **providers:** keep module access as released, so an update leaves member credentials valid ([#570](https://github.com/kicksideai/providers/issues/570)) ([d86d22e](https://github.com/kicksideai/providers/commit/d86d22e531b30909cd92ce566055b45abe574aad))

## [0.1.46](https://github.com/kicksideai/providers/compare/atlassian-v0.1.45...atlassian-v0.1.46) (2026-12-30)


### Bug Fixes

* **atlassian,gitlab,github,hubspot,salesforce,box,dropbox,fireflies,phantombuster:** connect to the addresses the installation declares ([#563](https://github.com/kicksideai/providers/issues/563)) ([06f7d09](https://github.com/kicksideai/providers/commit/06f7d098f12f5959ee70479846e99474e7501802))
* **github,gitlab,atlassian,linear:** remediate Wave 2 security, contract, and reliability audit findings ([#528](https://github.com/kicksideai/providers/issues/528)) ([32f85b3](https://github.com/kicksideai/providers/commit/32f85b3caacf7be63511ad1cbf3e1268d717fab7))
* **google,slack,notion,stripe,github,atlassian,simplefin,discord:** list every synced item before cleanup ([#557](https://github.com/kicksideai/providers/issues/557)) ([3c5a216](https://github.com/kicksideai/providers/commit/3c5a216c2391e8dbee7e30ef3b5ea9983d5f9df0))

## [0.1.45](https://github.com/kicksideai/providers/compare/atlassian-v0.1.44...atlassian-v0.1.45) (2026-12-26)


### Bug Fixes

* **security:** resolve Scan [#2](https://github.com/kicksideai/providers/issues/2)A findings in webscout, teams, kubernetes, kb10, and OAuth env vars ([#494](https://github.com/kicksideai/providers/issues/494)) ([aaf6e38](https://github.com/kicksideai/providers/commit/aaf6e382256c8ea92de1a845ec7de79601a1a01e))

## [0.1.44](https://github.com/kicksideai/providers/compare/atlassian-v0.1.43...atlassian-v0.1.44) (2026-12-25)


### Bug Fixes

* **providers:** restore canonical host defaults on ns.requirement entries for backward-compatible installation ([#486](https://github.com/kicksideai/providers/issues/486)) ([9f6760b](https://github.com/kicksideai/providers/commit/9f6760b32e75a4b4f53fa9fc8a32cec36a252533))

## [0.1.43](https://github.com/kicksideai/providers/compare/atlassian-v0.1.42...atlassian-v0.1.43) (2026-12-25)


### Bug Fixes

* **providers:** remove hardcoded app targets/defaults, redact 5xx responses, and preserve Telegram polling errors ([#484](https://github.com/kicksideai/providers/issues/484)) ([ed196ab](https://github.com/kicksideai/providers/commit/ed196ab628b81b5338715e7a145547da08e03eda))

## [0.1.42](https://github.com/kicksideai/providers/compare/atlassian-v0.1.41...atlassian-v0.1.42) (2026-12-25)


### Features

* **connections:** finish Kubernetes connection, unify bespoke connect UIs, and migrate all provider icons to offline tabler glyphs ([#473](https://github.com/kicksideai/providers/issues/473)) ([897238a](https://github.com/kicksideai/providers/commit/897238ab48905d2474cb17ae1b090c5611578b78))

## [0.1.41](https://github.com/kicksideai/providers/compare/atlassian-v0.1.40...atlassian-v0.1.41) (2026-12-25)


### Features

* **connections:** polish setup forms and mark technical schema fields advanced ([#465](https://github.com/kicksideai/providers/issues/465)) ([9cf3163](https://github.com/kicksideai/providers/commit/9cf3163d79cacccb187197302aa97dbc010b7ee1))


### Bug Fixes

* **providers:** restrict secret settings reads, require HTTPS endpoints, and extend secret contract tests ([#466](https://github.com/kicksideai/providers/issues/466)) ([4462f3f](https://github.com/kicksideai/providers/commit/4462f3ff93c56d4a0faebb58c12b5e02362f62b1))

## [0.1.40](https://github.com/kicksideai/providers/compare/atlassian-v0.1.39...atlassian-v0.1.40) (2026-12-24)


### Features

* **atlassian:** ask before write tools run ([#356](https://github.com/kicksideai/providers/issues/356)) ([468ebf0](https://github.com/kicksideai/providers/commit/468ebf0ae0c769a7cf07bdb0e93e4e49679e958b))


### Bug Fixes

* **ui:** severity text reads in both themes ([#377](https://github.com/kicksideai/providers/issues/377)) ([3abe7aa](https://github.com/kicksideai/providers/commit/3abe7aa72e366ebe12fb3086278622eb5b28b788))

## [0.1.39](https://github.com/kicksideai/providers/compare/atlassian-v0.1.38...atlassian-v0.1.39) (2026-12-22)


### Bug Fixes

* **providers:** connections follow the sharing rights: View reads, Edit writes ([3c11eeb](https://github.com/kicksideai/providers/commit/3c11eeb1ed72d6d87097b9bab2716290b0768127))
* **providers:** Writing through a shared connection needs "Edit this item"; ask the owner of the connection. ([f8dc88f](https://github.com/kicksideai/providers/commit/f8dc88f4ce7fa0248efb8b55c93309a3aea1eeef))
* **providers:** Writing through a shared connection needs "Edit this item"; ask the owner of the connection. ([4189276](https://github.com/kicksideai/providers/commit/41892764c24d4e71697d22ec267407643dcb1baf))

## [0.1.38](https://github.com/kicksideai/providers/compare/atlassian-v0.1.37...atlassian-v0.1.38) (2026-12-22)


### Bug Fixes

* each module's description says what a person can do with it ([#381](https://github.com/kicksideai/providers/issues/381)) ([efd8d9b](https://github.com/kicksideai/providers/commit/efd8d9b7fd1554d77891a110b2b9c68829f13b9c))

## [0.1.37](https://github.com/kicksideai/providers/compare/atlassian-v0.1.36...atlassian-v0.1.37) (2026-12-20)


### Bug Fixes

* **google, github, atlassian:** ask for a reconnect when the OAuth connection needs one ([#349](https://github.com/kicksideai/providers/issues/349)) ([b0a69d2](https://github.com/kicksideai/providers/commit/b0a69d20b4ba22044f6ad30a8783ddb32e116b03))

## [0.1.36](https://github.com/kicksideai/providers/compare/atlassian-v0.1.35...atlassian-v0.1.36) (2026-12-12)


### Bug Fixes

* keep credentials out of provider failure reports ([#305](https://github.com/kicksideai/providers/issues/305)) ([6edfba3](https://github.com/kicksideai/providers/commit/6edfba305b11ce110744c030a3629d3a7de8ff8d))

## [0.1.35](https://github.com/kicksideai/providers/compare/atlassian-v0.1.34...atlassian-v0.1.35) (2026-11-28)


### Bug Fixes

* **ui:** adopt SDK 0.0.71 lifecycle helpers ([#122](https://github.com/kicksideai/providers/issues/122)) ([ff78052](https://github.com/kicksideai/providers/commit/ff78052d535c03ba6be92979f1792f475724b8e0))

## [0.1.34](https://github.com/kicksideai/providers/compare/atlassian-v0.1.33...atlassian-v0.1.34) (2026-11-19)


### Bug Fixes

* require compatible encrypted provider dependencies ([#173](https://github.com/kicksideai/providers/issues/173)) ([508276b](https://github.com/kicksideai/providers/commit/508276b3183236b644609b48eae680e671fa6b89))

## [0.1.33](https://github.com/kicksideai/providers/compare/atlassian-v0.1.32...atlassian-v0.1.33) (2026-11-18)


### Bug Fixes

* declare encrypted provider credentials and trusted runtime access ([#105](https://github.com/kicksideai/providers/issues/105)) ([42cab0e](https://github.com/kicksideai/providers/commit/42cab0e6f4ddd00da4d56e3d2ab48b18cabe41ba))

## [0.1.32](https://github.com/kicksideai/providers/compare/atlassian-v0.1.31...atlassian-v0.1.32) (2026-11-17)


### Bug Fixes

* preserve web component host contracts and eager bundles ([#73](https://github.com/kicksideai/providers/issues/73)) ([1a81d7c](https://github.com/kicksideai/providers/commit/1a81d7cfc40dc9b85e44705f3cf0e5ae4acde29a))

## [0.1.31](https://github.com/kicksideai/providers/compare/atlassian-v0.1.30...atlassian-v0.1.31) (2026-11-09)


### Bug Fixes

* **providers:** clarify knowledge search and Atlassian picker controls ([#80](https://github.com/kicksideai/providers/issues/80)) ([e610bea](https://github.com/kicksideai/providers/commit/e610bea71e9ee30baf719d7797ccfa4d7001e037))

## [0.1.30](https://github.com/kicksideai/providers/compare/atlassian-v0.1.29...atlassian-v0.1.30) (2026-11-06)


### Features

* **memory:** typed long-term memory configured by the Memory trait ([#53](https://github.com/kicksideai/providers/issues/53)) ([9e5d646](https://github.com/kicksideai/providers/commit/9e5d6468593148ab57ae1b7bfe856b518aaec16f))

## [0.1.29](https://github.com/kicksideai/providers/compare/atlassian-v0.1.28...atlassian-v0.1.29) (2026-11-04)


### Bug Fixes

* **mcp-client:** show the MCP icon on OAuth connections ([ac820ae](https://github.com/kicksideai/providers/commit/ac820ae648f2a7cb1f1d8f90045aea937ba538f3))

## [0.1.28](https://github.com/kicksideai/providers/compare/atlassian-v0.1.27...atlassian-v0.1.28) (2026-10-23)


### Bug Fixes

* **atlassian:** require the capacity connection contract ([#41](https://github.com/kicksideai/providers/issues/41)) ([f7a8c3f](https://github.com/kicksideai/providers/commit/f7a8c3fd0f8d1b979185f04c68ab0f5f79e39c39))

## 0.1.27 (2026-10-17)

- Declare registry entry requirements with value_kind and default bindings.

## 0.1.23 (2026-10-09)

- Honor connection capacity at canonical provider transports (7c19888b)

## 0.1.22 (2026-10-08)

- fix: bound agent tool results and derive model checkpoint budgets (ff050198)
- chore: refresh locks to latest published dependencies (8f6ec35e)
- fix: bind Security in provider hosts and inspect supplied configs (88d42b29)
- build: rebuild bundles from source (1696370e)
- chore: refresh locks to latest published dependencies (61715074)
- Add selectable module access policies and native scope tests (5ae4742d)
- test: declare local siblings and refresh provider harness dependencies (38657c34)
- test(atlassian): prove provider failures through every source and sink (cd2efe77)
- fix(release): retain published provider snapshot metadata and locks (b70f940e)
- fix(atlassian): report inaccessible discovery products (f375d947)

## 0.1.21

Current published Hub version.

## 0.1.20

Current published Hub version.
