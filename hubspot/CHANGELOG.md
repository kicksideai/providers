# Changelog

## [0.1.66](https://github.com/kicksideai/providers/compare/hubspot-v0.1.65...hubspot-v0.1.66) (2026-12-30)


### Bug Fixes

* **providers:** keep module access as released, so an update leaves member credentials valid ([#570](https://github.com/kicksideai/providers/issues/570)) ([d86d22e](https://github.com/kicksideai/providers/commit/d86d22e531b30909cd92ce566055b45abe574aad))

## [0.1.65](https://github.com/kicksideai/providers/compare/hubspot-v0.1.64...hubspot-v0.1.65) (2026-12-30)


### Bug Fixes

* **atlassian,gitlab,github,hubspot,salesforce,box,dropbox,fireflies,phantombuster:** connect to the addresses the installation declares ([#563](https://github.com/kicksideai/providers/issues/563)) ([06f7d09](https://github.com/kicksideai/providers/commit/06f7d098f12f5959ee70479846e99474e7501802))
* **stripe-connection,hubspot:** remediate Wave 1 security and contract audit findings ([#525](https://github.com/kicksideai/providers/issues/525)) ([3a83fcc](https://github.com/kicksideai/providers/commit/3a83fcc7a8dced01798a511c2422d53c5c01f7b3))

## [0.1.64](https://github.com/kicksideai/providers/compare/hubspot-v0.1.63...hubspot-v0.1.64) (2026-12-26)


### Bug Fixes

* **providers:** redact 5xx HTTP errors, declare resource value_kind/private metadata, and enforce repo contract guards ([#488](https://github.com/kicksideai/providers/issues/488)) ([415736c](https://github.com/kicksideai/providers/commit/415736cd256c24129ea0f0d0093bbe2b7e233fc0))

## [0.1.63](https://github.com/kicksideai/providers/compare/hubspot-v0.1.62...hubspot-v0.1.63) (2026-12-25)


### Features

* **connections:** finish Kubernetes connection, unify bespoke connect UIs, and migrate all provider icons to offline tabler glyphs ([#473](https://github.com/kicksideai/providers/issues/473)) ([897238a](https://github.com/kicksideai/providers/commit/897238ab48905d2474cb17ae1b090c5611578b78))

## [0.1.62](https://github.com/kicksideai/providers/compare/hubspot-v0.1.61...hubspot-v0.1.62) (2026-12-24)


### Features

* **hubspot:** ask before write tools run ([#365](https://github.com/kicksideai/providers/issues/365)) ([ea0d55d](https://github.com/kicksideai/providers/commit/ea0d55ddf7b03361b10ecf541b4a582265b5a2b5))

## [0.1.61](https://github.com/kicksideai/providers/compare/hubspot-v0.1.60...hubspot-v0.1.61) (2026-12-24)


### Bug Fixes

* **hubspot:** object list opens at the first click while loading ([#382](https://github.com/kicksideai/providers/issues/382)) ([d652099](https://github.com/kicksideai/providers/commit/d652099075a4b1485fbc789f337473555cbd4c9c))

## [0.1.60](https://github.com/kicksideai/providers/compare/hubspot-v0.1.59...hubspot-v0.1.60) (2026-12-23)


### Bug Fixes

* **hubspot:** call HubSpot's 2026-09 API version ([#384](https://github.com/kicksideai/providers/issues/384)) ([10ac2e0](https://github.com/kicksideai/providers/commit/10ac2e09ed42659fab690cf90b2d6860ca937852))

## [0.1.59](https://github.com/kicksideai/providers/compare/hubspot-v0.1.58...hubspot-v0.1.59) (2026-12-22)


### Bug Fixes

* **providers:** connections follow the sharing rights: View reads, Edit writes ([3c11eeb](https://github.com/kicksideai/providers/commit/3c11eeb1ed72d6d87097b9bab2716290b0768127))
* **providers:** Writing through a shared connection needs "Edit this item"; ask the owner of the connection. ([f8dc88f](https://github.com/kicksideai/providers/commit/f8dc88f4ce7fa0248efb8b55c93309a3aea1eeef))
* **providers:** Writing through a shared connection needs "Edit this item"; ask the owner of the connection. ([4189276](https://github.com/kicksideai/providers/commit/41892764c24d4e71697d22ec267407643dcb1baf))

## [0.1.58](https://github.com/kicksideai/providers/compare/hubspot-v0.1.57...hubspot-v0.1.58) (2026-12-22)


### Bug Fixes

* each module's description says what a person can do with it ([#381](https://github.com/kicksideai/providers/issues/381)) ([efd8d9b](https://github.com/kicksideai/providers/commit/efd8d9b7fd1554d77891a110b2b9c68829f13b9c))

## [0.1.57](https://github.com/kicksideai/providers/compare/hubspot-v0.1.56...hubspot-v0.1.57) (2026-12-12)


### Features

* **hubspot:** filters and sort for search_objects in the reader tool ([#302](https://github.com/kicksideai/providers/issues/302)) ([2b702e1](https://github.com/kicksideai/providers/commit/2b702e15132d26cac176d0dc3fd97eaec83994f1))


### Bug Fixes

* keep credentials out of provider failure reports ([#305](https://github.com/kicksideai/providers/issues/305)) ([6edfba3](https://github.com/kicksideai/providers/commit/6edfba305b11ce110744c030a3629d3a7de8ff8d))

## [0.1.56](https://github.com/kicksideai/providers/compare/hubspot-v0.1.55...hubspot-v0.1.56) (2026-12-10)


### Bug Fixes

* **hubspot:** emit field clears only after a complete property read ([#296](https://github.com/kicksideai/providers/issues/296)) ([b09bbcc](https://github.com/kicksideai/providers/commit/b09bbcc9c63d75949a62517729fbd32d380b478f))

## [0.1.55](https://github.com/kicksideai/providers/compare/hubspot-v0.1.54...hubspot-v0.1.55) (2026-12-09)


### Bug Fixes

* **hubspot:** pass a property cleared in HubSpot as an empty field ([#291](https://github.com/kicksideai/providers/issues/291)) ([ae52efb](https://github.com/kicksideai/providers/commit/ae52efb914a740b5b51b7ba56da5a5ed9ea59df5))

## [0.1.54](https://github.com/kicksideai/providers/compare/hubspot-v0.1.53...hubspot-v0.1.54) (2026-12-05)


### Bug Fixes

* **hubspot:** declare attachment parser for CRM retention ([b8d664e](https://github.com/kicksideai/providers/commit/b8d664e8f8e8782a3688df357292ea2bccc0931e))
* **hubspot:** declare attachment parser for CRM retention ([142fc4e](https://github.com/kicksideai/providers/commit/142fc4ee22536fe181c0c63f14e6ce5f6484e294))

## [0.1.53](https://github.com/kicksideai/providers/compare/hubspot-v0.1.52...hubspot-v0.1.53) (2026-11-28)


### Bug Fixes

* **ui:** adopt SDK 0.0.71 lifecycle helpers ([#122](https://github.com/kicksideai/providers/issues/122)) ([ff78052](https://github.com/kicksideai/providers/commit/ff78052d535c03ba6be92979f1792f475724b8e0))

## [0.1.52](https://github.com/kicksideai/providers/compare/hubspot-v0.1.51...hubspot-v0.1.52) (2026-11-19)


### Bug Fixes

* require compatible encrypted provider dependencies ([#173](https://github.com/kicksideai/providers/issues/173)) ([508276b](https://github.com/kicksideai/providers/commit/508276b3183236b644609b48eae680e671fa6b89))

## [0.1.51](https://github.com/kicksideai/providers/compare/hubspot-v0.1.50...hubspot-v0.1.51) (2026-11-19)


### Bug Fixes

* trim text without pattern backtracking ([#134](https://github.com/kicksideai/providers/issues/134)) ([c8189a8](https://github.com/kicksideai/providers/commit/c8189a834b10bee5832d9c67fbe32d12c0c2acad))

## [0.1.50](https://github.com/kicksideai/providers/compare/hubspot-v0.1.49...hubspot-v0.1.50) (2026-11-18)


### Bug Fixes

* declare encrypted provider credentials and trusted runtime access ([#105](https://github.com/kicksideai/providers/issues/105)) ([42cab0e](https://github.com/kicksideai/providers/commit/42cab0e6f4ddd00da4d56e3d2ab48b18cabe41ba))

## [0.1.49](https://github.com/kicksideai/providers/compare/hubspot-v0.1.48...hubspot-v0.1.49) (2026-11-17)


### Bug Fixes

* preserve web component host contracts and eager bundles ([#73](https://github.com/kicksideai/providers/issues/73)) ([1a81d7c](https://github.com/kicksideai/providers/commit/1a81d7cfc40dc9b85e44705f3cf0e5ae4acde29a))

## [0.1.48](https://github.com/kicksideai/providers/compare/hubspot-v0.1.47...hubspot-v0.1.48) (2026-11-07)


### Bug Fixes

* **hubspot:** narrow files function inputs and responses from unknown ([#69](https://github.com/kicksideai/providers/issues/69)) ([5c1925d](https://github.com/kicksideai/providers/commit/5c1925de6a363f2c7eed139ce3f7049df920cff2))

## [0.1.47](https://github.com/kicksideai/providers/compare/hubspot-v0.1.46...hubspot-v0.1.47) (2026-11-07)


### Bug Fixes

* **hubspot:** expose the ids a merged object absorbed ([#67](https://github.com/kicksideai/providers/issues/67)) ([cb6c3c1](https://github.com/kicksideai/providers/commit/cb6c3c140446f56b3730faefdd7b05e5109ea0a2))

## [0.1.46](https://github.com/kicksideai/providers/compare/hubspot-v0.1.45...hubspot-v0.1.46) (2026-11-06)


### Features

* **memory:** typed long-term memory configured by the Memory trait ([#53](https://github.com/kicksideai/providers/issues/53)) ([9e5d646](https://github.com/kicksideai/providers/commit/9e5d6468593148ab57ae1b7bfe856b518aaec16f))

## [0.1.45](https://github.com/kicksideai/providers/compare/hubspot-v0.1.44...hubspot-v0.1.45) (2026-11-06)


### Features

* **hubspot:** download form file attachments (ATN-98) ([fb0f9ae](https://github.com/kicksideai/providers/commit/fb0f9aee9e81de400f241f7b59f51978b6f2db5b))


### Bug Fixes

* **hubspot:** bound attachment downloads and validate form links ([d373b79](https://github.com/kicksideai/providers/commit/d373b79bf2a85fa7d76e420314f65e0dacee4e0e))
* **hubspot:** take a form file's type from its HubSpot extension ([8d0c0d8](https://github.com/kicksideai/providers/commit/8d0c0d8d4ec0add2904210f44939b14413d6abb3))

## [0.1.44](https://github.com/kicksideai/providers/compare/hubspot-v0.1.43...hubspot-v0.1.44) (2026-11-04)


### Bug Fixes

* **mcp-client:** show the MCP icon on OAuth connections ([ac820ae](https://github.com/kicksideai/providers/commit/ac820ae648f2a7cb1f1d8f90045aea937ba538f3))

## [0.1.43](https://github.com/kicksideai/providers/compare/hubspot-v0.1.42...hubspot-v0.1.43) (2026-10-24)


### Bug Fixes

* **providers:** declare Connection capability floors ([#45](https://github.com/kicksideai/providers/issues/45)) ([84c3562](https://github.com/kicksideai/providers/commit/84c3562b06d6c4fe18b2a43be7eac01fab32b814))

## 0.1.42 (2026-10-17)

- Refresh packaged frontend assets and documentation.

## 0.1.41 (2026-10-16)

- Type paged read-tool results at the provider boundary.

## 0.1.38 (2026-10-09)

- Keep capacity-error details behind the provider's unknown-value boundary.
- Honor connection capacity at canonical provider transports (7c19888b)

## 0.1.37 (2026-10-08)

- fix: bound agent tool results and derive model checkpoint budgets (ff050198)
- chore: refresh locks to latest published dependencies (8f6ec35e)
- fix: bind Security in provider hosts and inspect supplied configs (88d42b29)
- build: rebuild bundles from source (1696370e)
- chore: refresh locks to latest published dependencies (61715074)
- Add selectable module access policies and native scope tests (5ae4742d)
- test: declare local siblings and refresh provider harness dependencies (38657c34)
- test(hubspot): preserve properties and identity across writable objects (c9e60174)
- fix(release): retain published provider snapshot metadata and locks (b70f940e)
- test(hubspot): prove read-only engagement sources and paged placement (d6c18951)

## 0.1.36

Current published Hub version.

## 0.1.34

Current published Hub version.
