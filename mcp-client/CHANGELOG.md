# Changelog

## [0.2.27](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.26...mcp-client-v0.2.27) (2027-01-01)


### Bug Fixes

* **mcp-client:** connect MCP servers on localhost and the local network ([#582](https://github.com/kicksideai/providers/issues/582)) ([3fb8fa6](https://github.com/kicksideai/providers/commit/3fb8fa6931e354acf567c6cf235c0b341f12aee4))

## [0.2.26](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.25...mcp-client-v0.2.26) (2026-12-30)


### Bug Fixes

* **providers:** keep module access as released, so an update leaves member credentials valid ([#570](https://github.com/kicksideai/providers/issues/570)) ([d86d22e](https://github.com/kicksideai/providers/commit/d86d22e531b30909cd92ce566055b45abe574aad))

## [0.2.25](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.24...mcp-client-v0.2.25) (2026-12-30)


### Bug Fixes

* **fireflies,salesforce,teams,mail-ses,mcp-client,airtable:** keep the provider's explanation and read rate limits from their status ([#568](https://github.com/kicksideai/providers/issues/568)) ([6466303](https://github.com/kicksideai/providers/commit/64663031314ed1cf8b6c16196a2cf133524ab63d))

## [0.2.24](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.23...mcp-client-v0.2.24) (2026-12-30)


### Bug Fixes

* **mcp-client,openapi,kb10,kubernetes,code_execution,webscout,llm-ocr,asr:** keep released behaviour for existing installations ([#564](https://github.com/kicksideai/providers/issues/564)) ([c9849bd](https://github.com/kicksideai/providers/commit/c9849bde6ca9c1fc820be6441bd05593ba81166a))
* **openapi,mcp-client,mail:** remediate Wave 5 security and contract audit findings ([#529](https://github.com/kicksideai/providers/issues/529)) ([b09fed6](https://github.com/kicksideai/providers/commit/b09fed6a49707db96f9a84789aa1a18a578c20f9))

## [0.2.23](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.22...mcp-client-v0.2.23) (2026-12-26)


### Bug Fixes

* **mcp-client:** strip runtime-owned keys from old private_context during reconnect rollback ([#495](https://github.com/kicksideai/providers/issues/495)) ([1b96f02](https://github.com/kicksideai/providers/commit/1b96f0208e9a391d5f57cd93a0bcb70283c4edfa))

## [0.2.22](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.21...mcp-client-v0.2.22) (2026-12-26)


### Bug Fixes

* **providers:** redact 5xx HTTP errors, declare resource value_kind/private metadata, and enforce repo contract guards ([#488](https://github.com/kicksideai/providers/issues/488)) ([415736c](https://github.com/kicksideai/providers/commit/415736cd256c24129ea0f0d0093bbe2b7e233fc0))

## [0.2.21](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.20...mcp-client-v0.2.21) (2026-12-25)


### Bug Fixes

* **providers:** restore canonical host defaults on ns.requirement entries for backward-compatible installation ([#486](https://github.com/kicksideai/providers/issues/486)) ([9f6760b](https://github.com/kicksideai/providers/commit/9f6760b32e75a4b4f53fa9fc8a32cec36a252533))

## [0.2.20](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.19...mcp-client-v0.2.20) (2026-12-25)


### Bug Fixes

* **providers:** remove hardcoded app targets/defaults, redact 5xx responses, and preserve Telegram polling errors ([#484](https://github.com/kicksideai/providers/issues/484)) ([ed196ab](https://github.com/kicksideai/providers/commit/ed196ab628b81b5338715e7a145547da08e03eda))

## [0.2.19](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.18...mcp-client-v0.2.19) (2026-12-25)


### Features

* **connections:** finish Kubernetes connection, unify bespoke connect UIs, and migrate all provider icons to offline tabler glyphs ([#473](https://github.com/kicksideai/providers/issues/473)) ([897238a](https://github.com/kicksideai/providers/commit/897238ab48905d2474cb17ae1b090c5611578b78))


### Bug Fixes

* **mcp-client:** attach deny_private_egress to supervisor.service lifecycle security ([#479](https://github.com/kicksideai/providers/issues/479)) ([3659b8d](https://github.com/kicksideai/providers/commit/3659b8d08b20c8e82e0f65a477b660799a0dc350))
* **mcp-client:** attach deny_private_egress to worker process and oauth metadata handler ([#477](https://github.com/kicksideai/providers/issues/477)) ([c49f1f3](https://github.com/kicksideai/providers/commit/c49f1f34acfe17de70caf93c2096e1634ef6a46f))
* **mcp-client:** resolve catalog layout tooltip, chip size, single-line strip, and badge contrast ([#480](https://github.com/kicksideai/providers/issues/480)) ([4791441](https://github.com/kicksideai/providers/commit/4791441f34aca54999941fe07b70ad2dcfb7cfef))

## [0.2.18](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.17...mcp-client-v0.2.18) (2026-12-25)


### Features

* **connections:** polish setup forms and mark technical schema fields advanced ([#465](https://github.com/kicksideai/providers/issues/465)) ([9cf3163](https://github.com/kicksideai/providers/commit/9cf3163d79cacccb187197302aa97dbc010b7ee1))
* **mcp-client:** curated remote MCP server catalog ([#450](https://github.com/kicksideai/providers/issues/450)) ([fdff107](https://github.com/kicksideai/providers/commit/fdff1073d63da5193e1798a1cf92fab7fc1f6d31))


### Bug Fixes

* **providers:** restrict secret settings reads, require HTTPS endpoints, and extend secret contract tests ([#466](https://github.com/kicksideai/providers/issues/466)) ([4462f3f](https://github.com/kicksideai/providers/commit/4462f3ff93c56d4a0faebb58c12b5e02362f62b1))
* **providers:** retry transient raft errors during singleton claim ([#453](https://github.com/kicksideai/providers/issues/453)) ([74c11cd](https://github.com/kicksideai/providers/commit/74c11cd2293c4ff1e4bbe2a3616fd81d332a2eb2))
* **providers:** use bundled tabler icons for mail transports and kx-tokens in mcp-client and kb10 ([#463](https://github.com/kicksideai/providers/issues/463)) ([8fb2f8b](https://github.com/kicksideai/providers/commit/8fb2f8b40057b577e981aa4a177887bc6b325127))
* **simplefin,webscout,mcp-client:** add outbound private-address deny policies and request bounds ([#460](https://github.com/kicksideai/providers/issues/460)) ([d2e9a90](https://github.com/kicksideai/providers/commit/d2e9a90490e54ea58544db29ae286061c9b0cf60))

## [0.2.17](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.16...mcp-client-v0.2.17) (2026-12-24)


### Bug Fixes

* **providers:** add bounded standby backoff on repeated MONITOR_DOWN ([#437](https://github.com/kicksideai/providers/issues/437)) ([8ccaecb](https://github.com/kicksideai/providers/commit/8ccaecbb0b55c4d7950003f87a7b724014f111b4))
* **providers:** standby monitor loops for CONSISTENT singletons and EVENTUAL dataflow policy ([#432](https://github.com/kicksideai/providers/issues/432)) ([23d0658](https://github.com/kicksideai/providers/commit/23d0658a18941cd2266ca63422668d9b7d8a7829))

## [0.2.16](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.15...mcp-client-v0.2.16) (2026-12-22)


### Bug Fixes

* client metadata address, fresh PhantomBuster results and two documentation repairs ([4d86a19](https://github.com/kicksideai/providers/commit/4d86a19b51a8c96349cd21dd9775a7eeefbb2f4a))
* **mcp-client:** the client id is the document URL of the public address ([c2583a4](https://github.com/kicksideai/providers/commit/c2583a44060b1f863e24b9174635b5e4a7fdb13f))

## [0.2.15](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.14...mcp-client-v0.2.15) (2026-12-22)


### Bug Fixes

* each module's description says what a person can do with it ([#381](https://github.com/kicksideai/providers/issues/381)) ([efd8d9b](https://github.com/kicksideai/providers/commit/efd8d9b7fd1554d77891a110b2b9c68829f13b9c))

## [0.2.14](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.13...mcp-client-v0.2.14) (2026-12-21)


### Bug Fixes

* **mcp-client:** the sign-in method cards show their whole description ([#378](https://github.com/kicksideai/providers/issues/378)) ([fd5f959](https://github.com/kicksideai/providers/commit/fd5f959e2b070c39de6d0a80760a5af36afd2e90))

## [0.2.13](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.12...mcp-client-v0.2.13) (2026-12-12)


### Bug Fixes

* keep credentials out of provider failure reports ([#305](https://github.com/kicksideai/providers/issues/305)) ([6edfba3](https://github.com/kicksideai/providers/commit/6edfba305b11ce110744c030a3629d3a7de8ff8d))

## [0.2.12](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.11...mcp-client-v0.2.12) (2026-11-28)


### Bug Fixes

* **ui:** adopt SDK 0.0.71 lifecycle helpers ([#122](https://github.com/kicksideai/providers/issues/122)) ([ff78052](https://github.com/kicksideai/providers/commit/ff78052d535c03ba6be92979f1792f475724b8e0))

## [0.2.11](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.10...mcp-client-v0.2.11) (2026-11-28)


### Bug Fixes

* **kb10:** restore schema on explicit migration rollback ([#254](https://github.com/kicksideai/providers/issues/254)) ([fc165c2](https://github.com/kicksideai/providers/commit/fc165c2bb1668784ecbfb7a2c0894af2ba42b687))

## [0.2.10](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.9...mcp-client-v0.2.10) (2026-11-19)


### Bug Fixes

* require compatible encrypted provider dependencies ([#173](https://github.com/kicksideai/providers/issues/173)) ([508276b](https://github.com/kicksideai/providers/commit/508276b3183236b644609b48eae680e671fa6b89))

## [0.2.9](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.8...mcp-client-v0.2.9) (2026-11-19)


### Bug Fixes

* trim text without pattern backtracking ([#134](https://github.com/kicksideai/providers/issues/134)) ([c8189a8](https://github.com/kicksideai/providers/commit/c8189a834b10bee5832d9c67fbe32d12c0c2acad))

## [0.2.8](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.7...mcp-client-v0.2.8) (2026-11-19)


### Bug Fixes

* **mcp-client:** include the public package in release gates ([#140](https://github.com/kicksideai/providers/issues/140)) ([6633648](https://github.com/kicksideai/providers/commit/663364871f6ba7f6dc705b80eca897a33836e9c7))

## [0.2.7](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.6...mcp-client-v0.2.7) (2026-11-18)


### Bug Fixes

* declare encrypted provider credentials and trusted runtime access ([#105](https://github.com/kicksideai/providers/issues/105)) ([42cab0e](https://github.com/kicksideai/providers/commit/42cab0e6f4ddd00da4d56e3d2ab48b18cabe41ba))

## [0.2.6](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.5...mcp-client-v0.2.6) (2026-11-17)


### Bug Fixes

* preserve web component host contracts and eager bundles ([#73](https://github.com/kicksideai/providers/issues/73)) ([1a81d7c](https://github.com/kicksideai/providers/commit/1a81d7cfc40dc9b85e44705f3cf0e5ae4acde29a))

## [0.2.5](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.4...mcp-client-v0.2.5) (2026-11-06)


### Features

* **memory:** typed long-term memory configured by the Memory trait ([#53](https://github.com/kicksideai/providers/issues/53)) ([9e5d646](https://github.com/kicksideai/providers/commit/9e5d6468593148ab57ae1b7bfe856b518aaec16f))

## [0.2.4](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.3...mcp-client-v0.2.4) (2026-11-04)


### Bug Fixes

* **mcp-client:** show the MCP icon on OAuth connections ([ac820ae](https://github.com/kicksideai/providers/commit/ac820ae648f2a7cb1f1d8f90045aea937ba538f3))

## [0.2.3](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.2...mcp-client-v0.2.3) (2026-10-23)


### Bug Fixes

* **mcp-client:** use OAuth ownership boundary and bound catalog walks ([#21](https://github.com/kicksideai/providers/issues/21)) ([ef75ffc](https://github.com/kicksideai/providers/commit/ef75ffc752952e53f9a6400db724591486965b07))

## [0.2.2](https://github.com/kicksideai/providers/compare/mcp-client-v0.2.1...mcp-client-v0.2.2) (2026-10-20)


### Features

* add OAuth MCP connections and repository agent tools ([#9](https://github.com/kicksideai/providers/issues/9)) ([691e6c2](https://github.com/kicksideai/providers/commit/691e6c204b54f5087915308966b751ddc070361b))


### Bug Fixes

* **mcp-client:** exclude development maps from release assets ([#11](https://github.com/kicksideai/providers/issues/11)) ([609d0ed](https://github.com/kicksideai/providers/commit/609d0ed6e61e9952552195e608ca64c80fcde43f))

## 0.2.1 (2026-10-17)

- Declare registry entry requirements with value_kind and default bindings.

## 0.1.12 (2026-10-09)

- Include emitted source-map resources in the module package.

## 0.1.11 (2026-10-08)

- fix: preserve native result bounds and refresh selected model limits (b9dc370d)
- fix: bound agent tool results and derive model checkpoint budgets (ff050198)
- chore: refresh locks to latest published dependencies (8f6ec35e)
- build: rebuild bundles from source (1696370e)
- chore: refresh locks to latest published dependencies (61715074)
- test: declare transitive security catalog kinds in provider hosts (5327e663)
- fix: retain remote MCP tool diagnostics in errors (75709437)
- Add selectable module access policies and native scope tests (5ae4742d)
- fix(mcp-client): preserve error tuples and retain healthy worker sessions (593d9c89)
- test: declare local siblings and refresh provider harness dependencies (38657c34)
- Document remote MCP tool error results at the client contract (c72b9099)
- fix(release): retain published provider snapshot metadata and locks (b70f940e)
- fix(mcp-client): preserve bounded results and visible tool errors (1b1ab5a0)

## 0.1.10

Current published Hub version.

## 0.1.9

Current published Hub version.
