# Changelog

## [0.1.54](https://github.com/kicksideai/providers/compare/google-v0.1.52...google-v0.1.54) (2027-01-01)


### Bug Fixes

* **google,wordpress,kubernetes:** module access covers the whole connection ([#575](https://github.com/kicksideai/providers/issues/575)) ([b7cc096](https://github.com/kicksideai/providers/commit/b7cc096c97e6b2bbc6f4e1f428fa0307bfd6d8d4))

## [0.1.52](https://github.com/kicksideai/providers/compare/google-v0.1.51...google-v0.1.52) (2026-12-30)


### Features

* **google:** add Google Ads REST API v26 support to kickside/google ([#549](https://github.com/kicksideai/providers/issues/549)) ([2c1212f](https://github.com/kicksideai/providers/commit/2c1212f85dda8712c0dba0675d7af025547f4a0b))
* **google:** implement shared kickside.mailbox:driver contract for Gmail ([#540](https://github.com/kicksideai/providers/issues/540)) ([dbbc7a6](https://github.com/kicksideai/providers/commit/dbbc7a62e0f1e4c5cad4e1fed552d117eb56e639))


### Bug Fixes

* **google,slack,notion,stripe,github,atlassian,simplefin,discord:** list every synced item before cleanup ([#557](https://github.com/kicksideai/providers/issues/557)) ([3c5a216](https://github.com/kicksideai/providers/commit/3c5a216c2391e8dbee7e30ef3b5ea9983d5f9df0))
* **google:** enforce read/write tool boundaries and harden client/sink security ([#527](https://github.com/kicksideai/providers/issues/527)) ([b04eaf0](https://github.com/kicksideai/providers/commit/b04eaf0784a6987305e0fac39b45e8b6bb8b03a5))
* **telegram,discord,slack,microsoft,notion,teams,google,wordpress,mail-ses:** keep released behaviour for existing installations ([#562](https://github.com/kicksideai/providers/issues/562)) ([24ff3cd](https://github.com/kicksideai/providers/commit/24ff3cd16416f9187db52d8ef33b6060170fbcc6))

## [0.1.51](https://github.com/kicksideai/providers/compare/google-v0.1.50...google-v0.1.51) (2026-12-26)


### Bug Fixes

* **providers:** redact 5xx HTTP errors, declare resource value_kind/private metadata, and enforce repo contract guards ([#488](https://github.com/kicksideai/providers/issues/488)) ([415736c](https://github.com/kicksideai/providers/commit/415736cd256c24129ea0f0d0093bbe2b7e233fc0))
* **security:** resolve Scan [#2](https://github.com/kicksideai/providers/issues/2)A findings in webscout, teams, kubernetes, kb10, and OAuth env vars ([#494](https://github.com/kicksideai/providers/issues/494)) ([aaf6e38](https://github.com/kicksideai/providers/commit/aaf6e382256c8ea92de1a845ec7de79601a1a01e))

## [0.1.50](https://github.com/kicksideai/providers/compare/google-v0.1.49...google-v0.1.50) (2026-12-25)


### Bug Fixes

* **providers:** restore canonical host defaults on ns.requirement entries for backward-compatible installation ([#486](https://github.com/kicksideai/providers/issues/486)) ([9f6760b](https://github.com/kicksideai/providers/commit/9f6760b32e75a4b4f53fa9fc8a32cec36a252533))

## [0.1.49](https://github.com/kicksideai/providers/compare/google-v0.1.48...google-v0.1.49) (2026-12-25)


### Bug Fixes

* **providers:** remove hardcoded app targets/defaults, redact 5xx responses, and preserve Telegram polling errors ([#484](https://github.com/kicksideai/providers/issues/484)) ([ed196ab](https://github.com/kicksideai/providers/commit/ed196ab628b81b5338715e7a145547da08e03eda))

## [0.1.48](https://github.com/kicksideai/providers/compare/google-v0.1.47...google-v0.1.48) (2026-12-25)


### Bug Fixes

* **providers:** restrict secret settings reads, require HTTPS endpoints, and extend secret contract tests ([#466](https://github.com/kicksideai/providers/issues/466)) ([4462f3f](https://github.com/kicksideai/providers/commit/4462f3ff93c56d4a0faebb58c12b5e02362f62b1))

## [0.1.47](https://github.com/kicksideai/providers/compare/google-v0.1.46...google-v0.1.47) (2026-12-24)


### Features

* **google:** ask before write tools run ([#364](https://github.com/kicksideai/providers/issues/364)) ([31733c2](https://github.com/kicksideai/providers/commit/31733c2815b3d5efffa07fc0c500556e06a00198))


### Bug Fixes

* **ui:** severity text reads in both themes ([#377](https://github.com/kicksideai/providers/issues/377)) ([3abe7aa](https://github.com/kicksideai/providers/commit/3abe7aa72e366ebe12fb3086278622eb5b28b788))

## [0.1.46](https://github.com/kicksideai/providers/compare/google-v0.1.45...google-v0.1.46) (2026-12-23)


### Bug Fixes

* **google:** return nil dest_ref when deleting a Gmail draft ([#412](https://github.com/kicksideai/providers/issues/412)) ([dc437a0](https://github.com/kicksideai/providers/commit/dc437a0e30d5d512ba9c3d75a9d193a008b0a159))
* **google:** return only the time of private calendar events ([#411](https://github.com/kicksideai/providers/issues/411)) ([04a2369](https://github.com/kicksideai/providers/commit/04a2369b84e6b175689140b10da167ed170c7ecb))

## [0.1.45](https://github.com/kicksideai/providers/compare/google-v0.1.44...google-v0.1.45) (2026-12-22)


### Bug Fixes

* client metadata address, fresh PhantomBuster results and two documentation repairs ([4d86a19](https://github.com/kicksideai/providers/commit/4d86a19b51a8c96349cd21dd9775a7eeefbb2f4a))

## [0.1.44](https://github.com/kicksideai/providers/compare/google-v0.1.43...google-v0.1.44) (2026-12-22)


### Bug Fixes

* **providers:** connections follow the sharing rights: View reads, Edit writes ([3c11eeb](https://github.com/kicksideai/providers/commit/3c11eeb1ed72d6d87097b9bab2716290b0768127))
* **providers:** Writing through a shared connection needs "Edit this item"; ask the owner of the connection. ([f8dc88f](https://github.com/kicksideai/providers/commit/f8dc88f4ce7fa0248efb8b55c93309a3aea1eeef))
* **providers:** Writing through a shared connection needs "Edit this item"; ask the owner of the connection. ([4189276](https://github.com/kicksideai/providers/commit/41892764c24d4e71697d22ec267407643dcb1baf))

## [0.1.43](https://github.com/kicksideai/providers/compare/google-v0.1.42...google-v0.1.43) (2026-12-22)


### Bug Fixes

* each module's description says what a person can do with it ([#381](https://github.com/kicksideai/providers/issues/381)) ([efd8d9b](https://github.com/kicksideai/providers/commit/efd8d9b7fd1554d77891a110b2b9c68829f13b9c))

## [0.1.42](https://github.com/kicksideai/providers/compare/google-v0.1.41...google-v0.1.42) (2026-12-20)


### Bug Fixes

* **google, github, atlassian:** ask for a reconnect when the OAuth connection needs one ([#349](https://github.com/kicksideai/providers/issues/349)) ([b0a69d2](https://github.com/kicksideai/providers/commit/b0a69d20b4ba22044f6ad30a8783ddb32e116b03))

## [0.1.41](https://github.com/kicksideai/providers/compare/google-v0.1.40...google-v0.1.41) (2026-12-15)


### Features

* **google:** draft replies inside a Gmail thread ([ca3d2cf](https://github.com/kicksideai/providers/commit/ca3d2cf3851956903414ca60b7348fbb663f2633))


### Bug Fixes

* **google:** return a failed thread lookup as the Gmail domain error ([0770e3f](https://github.com/kicksideai/providers/commit/0770e3fca1ff3f9db8eab92a798d79376b71f5ca))
* **google:** skip drafts when choosing the message a reply answers ([b63c15f](https://github.com/kicksideai/providers/commit/b63c15fad347fc1b49d58e533bc758c6d11337f4))

## [0.1.40](https://github.com/kicksideai/providers/compare/google-v0.1.39...google-v0.1.40) (2026-12-13)


### Bug Fixes

* address provider audit findings ([#320](https://github.com/kicksideai/providers/issues/320)) ([c8051de](https://github.com/kicksideai/providers/commit/c8051de07ecd02bd4c24e21d24163b8e0439ce0a))

## [0.1.39](https://github.com/kicksideai/providers/compare/google-v0.1.38...google-v0.1.39) (2026-12-13)


### Features

* **google:** complete the Search Console reader toolkit ([#304](https://github.com/kicksideai/providers/issues/304)) ([94566c4](https://github.com/kicksideai/providers/commit/94566c43705630abe4521f42dde698c8d817a4ae))

## [0.1.38](https://github.com/kicksideai/providers/compare/google-v0.1.37...google-v0.1.38) (2026-12-09)


### Features

* sync nested Drive folders and show paths ([#264](https://github.com/kicksideai/providers/issues/264)) ([135dc91](https://github.com/kicksideai/providers/commit/135dc91a57ff79b79741c7068a454c4a71e0be6a))

## [0.1.37](https://github.com/kicksideai/providers/compare/google-v0.1.36...google-v0.1.37) (2026-12-09)


### Features

* **google:** support individual Drive file sources ([#263](https://github.com/kicksideai/providers/issues/263)) ([#288](https://github.com/kicksideai/providers/issues/288)) ([61ecc83](https://github.com/kicksideai/providers/commit/61ecc83b5a9f481cc5b1fb62ec1da5863b015fca))

## [0.1.36](https://github.com/kicksideai/providers/compare/google-v0.1.35...google-v0.1.36) (2026-12-08)


### Bug Fixes

* **google:** support scoped Drive folder removals ([#262](https://github.com/kicksideai/providers/issues/262)) ([467ccae](https://github.com/kicksideai/providers/commit/467ccaeec3375b976aad7bb4968028f96976711d))

## [0.1.35](https://github.com/kicksideai/providers/compare/google-v0.1.34...google-v0.1.35) (2026-11-28)


### Features

* **google:** import a Google Sheet into a data store from the chat ([#249](https://github.com/kicksideai/providers/issues/249)) ([6cfa896](https://github.com/kicksideai/providers/commit/6cfa896e4a4d81e599291d03407b8d35127dc378))


### Bug Fixes

* **ui:** adopt SDK 0.0.71 lifecycle helpers ([#122](https://github.com/kicksideai/providers/issues/122)) ([ff78052](https://github.com/kicksideai/providers/commit/ff78052d535c03ba6be92979f1792f475724b8e0))

## [0.1.34](https://github.com/kicksideai/providers/compare/google-v0.1.33...google-v0.1.34) (2026-11-19)


### Features

* **google:** discover My Drive and shared-drive folders ([#177](https://github.com/kicksideai/providers/issues/177)) ([21b4cdd](https://github.com/kicksideai/providers/commit/21b4cdd2a3700af8fa96cef4aacd6866035b8556))

## [0.1.33](https://github.com/kicksideai/providers/compare/google-v0.1.32...google-v0.1.33) (2026-11-19)


### Features

* **google:** enumerate versioned Drive attachments ([72a75cf](https://github.com/kicksideai/providers/commit/72a75cf765bfa8792a685191d440fe9fd058204a))

## [0.1.32](https://github.com/kicksideai/providers/compare/google-v0.1.31...google-v0.1.32) (2026-11-19)


### Bug Fixes

* trim text without pattern backtracking ([#134](https://github.com/kicksideai/providers/issues/134)) ([c8189a8](https://github.com/kicksideai/providers/commit/c8189a834b10bee5832d9c67fbe32d12c0c2acad))

## [0.1.31](https://github.com/kicksideai/providers/compare/google-v0.1.30...google-v0.1.31) (2026-11-18)


### Bug Fixes

* **google:** include shared drive items in Drive reads ([#135](https://github.com/kicksideai/providers/issues/135)) ([09229bd](https://github.com/kicksideai/providers/commit/09229bd4bde0ef2aa6e3cab9ab7cdd59c38b0c51))

## [0.1.30](https://github.com/kicksideai/providers/compare/google-v0.1.29...google-v0.1.30) (2026-11-17)


### Bug Fixes

* preserve web component host contracts and eager bundles ([#73](https://github.com/kicksideai/providers/issues/73)) ([1a81d7c](https://github.com/kicksideai/providers/commit/1a81d7cfc40dc9b85e44705f3cf0e5ae4acde29a))

## [0.1.29](https://github.com/kicksideai/providers/compare/google-v0.1.28...google-v0.1.29) (2026-11-06)


### Features

* **memory:** typed long-term memory configured by the Memory trait ([#53](https://github.com/kicksideai/providers/issues/53)) ([9e5d646](https://github.com/kicksideai/providers/commit/9e5d6468593148ab57ae1b7bfe856b518aaec16f))

## [0.1.28](https://github.com/kicksideai/providers/compare/google-v0.1.27...google-v0.1.28) (2026-11-04)


### Bug Fixes

* **mcp-client:** show the MCP icon on OAuth connections ([ac820ae](https://github.com/kicksideai/providers/commit/ac820ae648f2a7cb1f1d8f90045aea937ba538f3))

## [0.1.27](https://github.com/kicksideai/providers/compare/google-v0.1.26...google-v0.1.27) (2026-10-24)


### Bug Fixes

* **providers:** declare Connection capability floors ([#45](https://github.com/kicksideai/providers/issues/45)) ([84c3562](https://github.com/kicksideai/providers/commit/84c3562b06d6c4fe18b2a43be7eac01fab32b814))

## 0.1.26 (2026-10-17)

- Refresh packaged module descriptions and documentation.

## 0.1.22 (2026-10-09)

- Honor connection capacity at canonical provider transports (7c19888b)

## 0.1.21 (2026-10-08)

- fix: bound agent tool results and derive model checkpoint budgets (ff050198)
- chore: refresh locks to latest published dependencies (8f6ec35e)
- fix: bind Security in provider hosts and inspect supplied configs (88d42b29)
- build: rebuild bundles from source (1696370e)
- chore: refresh locks to latest published dependencies (61715074)
- Add selectable module access policies and native scope tests (5ae4742d)
- test: declare local siblings and refresh provider harness dependencies (38657c34)
- fix(release): retain published provider snapshot metadata and locks (b70f940e)
- fix(google): refresh through OAuth and retry API 401 once (EE2-2445) (6b84bcc3)

## 0.1.20

Current published Hub version.

## 0.1.19

Current published Hub version.
