# Changelog

## [0.2.93](https://github.com/kicksideai/providers/compare/kb10-v0.2.91...kb10-v0.2.93) (2027-01-01)


### Bug Fixes

* **kb10:** a merged live edit cannot be replaced by a stale editor room ([#577](https://github.com/kicksideai/providers/issues/577)) ([04cb8d1](https://github.com/kicksideai/providers/commit/04cb8d1e78dc606cab4a224768bf975d21503d1c))
* **kb10:** members keep the rights their knowledge bases need ([#580](https://github.com/kicksideai/providers/issues/580)) ([5a45383](https://github.com/kicksideai/providers/commit/5a4538340117bf80902ebbdda79477b1415f2ddb))

## [0.2.91](https://github.com/kicksideai/providers/compare/kb10-v0.2.90...kb10-v0.2.91) (2026-12-30)


### Bug Fixes

* **kb10,memory,search-index,asr,llm-ocr:** remediate Wave 7 security, cross-tenant ACL, and reliability audit findings ([#539](https://github.com/kicksideai/providers/issues/539)) ([9448516](https://github.com/kicksideai/providers/commit/9448516d11f3c11332092d9dcf2439033fa707b9))
* **mcp-client,openapi,kb10,kubernetes,code_execution,webscout,llm-ocr,asr:** keep released behaviour for existing installations ([#564](https://github.com/kicksideai/providers/issues/564)) ([c9849bd](https://github.com/kicksideai/providers/commit/c9849bde6ca9c1fc820be6441bd05593ba81166a))

## [0.2.90](https://github.com/kicksideai/providers/compare/kb10-v0.2.89...kb10-v0.2.90) (2026-12-28)


### Bug Fixes

* **kb10:** serialize empty headings_json as [], add extension export indexes, and expand portability tests ([#512](https://github.com/kicksideai/providers/issues/512)) ([b8a7795](https://github.com/kicksideai/providers/commit/b8a7795188f607de615c030e4f92a227c0df8275))

## [0.2.89](https://github.com/kicksideai/providers/compare/kb10-v0.2.88...kb10-v0.2.89) (2026-12-28)


### Bug Fixes

* **kb10:** export and import folders, document org/versions/collab, and wiki pages/links ([#511](https://github.com/kicksideai/providers/issues/511)) ([000db9e](https://github.com/kicksideai/providers/commit/000db9e75b1cea9c58325ff12b02e718d1792441))
* resolve kb10 and simplefin UI audit defects ([#509](https://github.com/kicksideai/providers/issues/509)) ([c87ec31](https://github.com/kicksideai/providers/commit/c87ec316b7697d6fc15bc03305c890d5e69f4026))

## [0.2.88](https://github.com/kicksideai/providers/compare/kb10-v0.2.87...kb10-v0.2.88) (2026-12-26)


### Bug Fixes

* **kb10:** leave live document room when switching to Graph and skip teardown after KB deletion ([#502](https://github.com/kicksideai/providers/issues/502)) ([d08b8e6](https://github.com/kicksideai/providers/commit/d08b8e694e3f8dd29ef72463e4451eed119fc524))

## [0.2.87](https://github.com/kicksideai/providers/compare/kb10-v0.2.86...kb10-v0.2.87) (2026-12-26)


### Bug Fixes

* **kb10:** classify missing store lookup as 404 in graph endpoint ([#499](https://github.com/kicksideai/providers/issues/499)) ([f3546e4](https://github.com/kicksideai/providers/commit/f3546e413c857305118ed2e961aa5f25a6733960))

## [0.2.86](https://github.com/kicksideai/providers/compare/kb10-v0.2.85...kb10-v0.2.86) (2026-12-26)


### Features

* **kb10:** optimize wiki performance, seamless graph-document navigation, and allowlist markdown sanitization ([#489](https://github.com/kicksideai/providers/issues/489)) ([9289d94](https://github.com/kicksideai/providers/commit/9289d945f2a90ddfda2673891490a0badaaaf09c))


### Bug Fixes

* **providers:** redact 5xx HTTP errors, declare resource value_kind/private metadata, and enforce repo contract guards ([#488](https://github.com/kicksideai/providers/issues/488)) ([415736c](https://github.com/kicksideai/providers/commit/415736cd256c24129ea0f0d0093bbe2b7e233fc0))
* **security:** resolve Scan [#2](https://github.com/kicksideai/providers/issues/2)A findings in webscout, teams, kubernetes, kb10, and OAuth env vars ([#494](https://github.com/kicksideai/providers/issues/494)) ([aaf6e38](https://github.com/kicksideai/providers/commit/aaf6e382256c8ea92de1a845ec7de79601a1a01e))

## [0.2.85](https://github.com/kicksideai/providers/compare/kb10-v0.2.84...kb10-v0.2.85) (2026-12-25)


### Bug Fixes

* **providers:** remove hardcoded app targets/defaults, redact 5xx responses, and preserve Telegram polling errors ([#484](https://github.com/kicksideai/providers/issues/484)) ([ed196ab](https://github.com/kicksideai/providers/commit/ed196ab628b81b5338715e7a145547da08e03eda))

## [0.2.84](https://github.com/kicksideai/providers/compare/kb10-v0.2.83...kb10-v0.2.84) (2026-12-25)


### Bug Fixes

* **kb10:** expose wiki and node read tools with meta.public ([#449](https://github.com/kicksideai/providers/issues/449)) ([9690d60](https://github.com/kicksideai/providers/commit/9690d60f899acf4c0cf4ff8fd1c3b759c8f883b6))
* **providers:** retry transient raft errors during singleton claim ([#453](https://github.com/kicksideai/providers/issues/453)) ([74c11cd](https://github.com/kicksideai/providers/commit/74c11cd2293c4ff1e4bbe2a3616fd81d332a2eb2))
* **providers:** use bundled tabler icons for mail transports and kx-tokens in mcp-client and kb10 ([#463](https://github.com/kicksideai/providers/issues/463)) ([8fb2f8b](https://github.com/kicksideai/providers/commit/8fb2f8b40057b577e981aa4a177887bc6b325127))

## [0.2.83](https://github.com/kicksideai/providers/compare/kb10-v0.2.82...kb10-v0.2.83) (2026-12-24)


### Bug Fixes

* **kb10:** trigger conflict-exit compensation on stale settle conflicts ([#445](https://github.com/kicksideai/providers/issues/445)) ([384aada](https://github.com/kicksideai/providers/commit/384aada262c25e1a2551ad63c7b55d547344e8e3))

## [0.2.82](https://github.com/kicksideai/providers/compare/kb10-v0.2.81...kb10-v0.2.82) (2026-12-24)


### Features

* **kb10:** sync wiki headings and links when documents are ingested ([#440](https://github.com/kicksideai/providers/issues/440)) ([1ecf39f](https://github.com/kicksideai/providers/commit/1ecf39f2964cdc3a0f114d00b44803e98f4292be))

## [0.2.81](https://github.com/kicksideai/providers/compare/kb10-v0.2.80...kb10-v0.2.81) (2026-12-24)


### Features

* **kb10:** ask before concept merge tools run ([#366](https://github.com/kicksideai/providers/issues/366)) ([88d62b3](https://github.com/kicksideai/providers/commit/88d62b39ebfe841a4cb802e9290cd5f825f2446a))
* **kb10:** expose ListWikiPages, ReadWikiPage, and GetWikiLinks via wiki_reader trait ([#439](https://github.com/kicksideai/providers/issues/439)) ([1f2c098](https://github.com/kicksideai/providers/commit/1f2c09848bdaaf2a4f974e31391d81c030cc54ed))

## [0.2.80](https://github.com/kicksideai/providers/compare/kb10-v0.2.79...kb10-v0.2.80) (2026-12-24)


### Features

* **kb10:** add read-only wiki browsing MCP tools and fix sync_document insert order ([#436](https://github.com/kicksideai/providers/issues/436)) ([a1cf9a7](https://github.com/kicksideai/providers/commit/a1cf9a7038d5185d9aadd6cfed3ce435c13b4ea8))


### Bug Fixes

* **modules:** ship user-facing Hub READMEs and add contract guard ([#435](https://github.com/kicksideai/providers/issues/435)) ([60246b1](https://github.com/kicksideai/providers/commit/60246b1ffd74bf9c6157bf0cf197a7cb9e84e985))
* **providers:** add bounded standby backoff on repeated MONITOR_DOWN ([#437](https://github.com/kicksideai/providers/issues/437)) ([8ccaecb](https://github.com/kicksideai/providers/commit/8ccaecbb0b55c4d7950003f87a7b724014f111b4))
* **providers:** standby monitor loops for CONSISTENT singletons and EVENTUAL dataflow policy ([#432](https://github.com/kicksideai/providers/issues/432)) ([23d0658](https://github.com/kicksideai/providers/commit/23d0658a18941cd2266ca63422668d9b7d8a7829))

## [0.2.79](https://github.com/kicksideai/providers/compare/kb10-v0.2.78...kb10-v0.2.79) (2026-12-23)


### Features

* **kb10:** add yrs-wasm Y.XmlFragment markdown serializer, daily dirty-document reconciler, and EVENTUAL doc_room conflict compensation ([#431](https://github.com/kicksideai/providers/issues/431)) ([77a9aa8](https://github.com/kicksideai/providers/commit/77a9aa8c855d86f1aeb6f04c78544e21e9c2e7e9))

## [0.2.78](https://github.com/kicksideai/providers/compare/kb10-v0.2.77...kb10-v0.2.78) (2026-12-23)


### Features

* **kb10:** overhaul Wiki with page hierarchy, [[Page#Section]] links, and interactive graph ([#429](https://github.com/kicksideai/providers/issues/429)) ([e3ba4c8](https://github.com/kicksideai/providers/commit/e3ba4c81775339079c5eb830b089a5df3bcf2c5f))

## [0.2.77](https://github.com/kicksideai/providers/compare/kb10-v0.2.76...kb10-v0.2.77) (2026-12-23)


### Features

* **kb10:** facelift Wiki rail, multi-doc table, topic overview, and direct Tiptap pages ([#427](https://github.com/kicksideai/providers/issues/427)) ([dae2e48](https://github.com/kicksideai/providers/commit/dae2e48a329f9bbc792983e931da0de0cfa5fc35))

## [0.2.76](https://github.com/kicksideai/providers/compare/kb10-v0.2.75...kb10-v0.2.76) (2026-12-23)


### Bug Fixes

* **kb10:** harden doc_room lifecycle, presence TTL eviction, Tiptap teardown, and history diff rendering ([#425](https://github.com/kicksideai/providers/issues/425)) ([f573228](https://github.com/kicksideai/providers/commit/f573228aaf53be2bdf512ffd306037bc01755884))

## [0.2.75](https://github.com/kicksideai/providers/compare/kb10-v0.2.74...kb10-v0.2.75) (2026-12-23)


### Features

* **kb10:** Tiptap 3 visual collaborative editor, Library folders/templates/trash, suggestions, comments, and inline visual history ([#423](https://github.com/kicksideai/providers/issues/423)) ([61c7108](https://github.com/kicksideai/providers/commit/61c7108733109a535317c2dbcd111d2b63c0fe6d))

## [0.2.74](https://github.com/kicksideai/providers/compare/kb10-v0.2.73...kb10-v0.2.74) (2026-12-23)


### Features

* **kb10:** add editable versioned documents, selective chunk re-embedding, and yrs live collaboration ([#417](https://github.com/kicksideai/providers/issues/417)) ([25371f8](https://github.com/kicksideai/providers/commit/25371f80133f95611d8e8bfcc06499f12fcf9072))

## [0.2.73](https://github.com/kicksideai/providers/compare/kb10-v0.2.72...kb10-v0.2.73) (2026-12-22)


### Bug Fixes

* client metadata address, fresh PhantomBuster results and two documentation repairs ([4d86a19](https://github.com/kicksideai/providers/commit/4d86a19b51a8c96349cd21dd9775a7eeefbb2f4a))

## [0.2.72](https://github.com/kicksideai/providers/compare/kb10-v0.2.71...kb10-v0.2.72) (2026-12-22)


### Bug Fixes

* each module's description says what a person can do with it ([#381](https://github.com/kicksideai/providers/issues/381)) ([efd8d9b](https://github.com/kicksideai/providers/commit/efd8d9b7fd1554d77891a110b2b9c68829f13b9c))
* **kb10:** stop refreshing once a knowledge base is being deleted ([83e1203](https://github.com/kicksideai/providers/commit/83e1203c9316126601cfff3e885bd8b8e7b85314))
* **kb10:** stop refreshing once component deletion begins ([8963387](https://github.com/kicksideai/providers/commit/896338710f4457e63165b69d49c53c20446f4604))

## [0.2.71](https://github.com/kicksideai/providers/compare/kb10-v0.2.70...kb10-v0.2.71) (2026-12-21)


### Bug Fixes

* **kb10:** quiet text takes the muted text colour ([#353](https://github.com/kicksideai/providers/issues/353)) ([95f04d8](https://github.com/kicksideai/providers/commit/95f04d8b9b26ab12c3787ac9c3a943bc21fa4a67))

## [0.2.70](https://github.com/kicksideai/providers/compare/kb10-v0.2.69...kb10-v0.2.70) (2026-12-20)


### Bug Fixes

* **kb10:** offer document add and delete only to callers with write access ([#347](https://github.com/kicksideai/providers/issues/347)) ([7b86141](https://github.com/kicksideai/providers/commit/7b8614198613c63c80ba80eb4996b108bef80a6b))

## [0.2.69](https://github.com/kicksideai/providers/compare/kb10-v0.2.68...kb10-v0.2.69) (2026-12-17)


### Bug Fixes

* **kb10:** keep the title of an ingested document in its metadata ([#334](https://github.com/kicksideai/providers/issues/334)) ([1bca317](https://github.com/kicksideai/providers/commit/1bca317eaa59c7e50ede5d65e69ec150775d8ebf))

## [0.2.68](https://github.com/kicksideai/providers/compare/kb10-v0.2.67...kb10-v0.2.68) (2026-12-17)


### Bug Fixes

* **kb10:** name the document of every query result in title ([#333](https://github.com/kicksideai/providers/issues/333)) ([618c7c1](https://github.com/kicksideai/providers/commit/618c7c1217aed28d94f7be315cf2381955925df4))

## [0.2.67](https://github.com/kicksideai/providers/compare/kb10-v0.2.66...kb10-v0.2.67) (2026-12-14)


### Bug Fixes

* **kb10:** settle PostgreSQL migration and restore query observations ([#322](https://github.com/kicksideai/providers/issues/322)) ([626a653](https://github.com/kicksideai/providers/commit/626a6532014b12d49e7cfc9ccef00bcf9b58a2bc))

## [0.2.66](https://github.com/kicksideai/providers/compare/kb10-v0.2.65...kb10-v0.2.66) (2026-12-13)


### Bug Fixes

* address provider audit findings ([#320](https://github.com/kicksideai/providers/issues/320)) ([c8051de](https://github.com/kicksideai/providers/commit/c8051de07ecd02bd4c24e21d24163b8e0439ce0a))

## [0.2.65](https://github.com/kicksideai/providers/compare/kb10-v0.2.64...kb10-v0.2.65) (2026-12-13)


### Bug Fixes

* **kb10:** enforce embedding token windows per input ([#317](https://github.com/kicksideai/providers/issues/317)) ([3d034ea](https://github.com/kicksideai/providers/commit/3d034eaf0dd2833878a0968d7f6b4f6faeeb1695))

## [0.2.64](https://github.com/kicksideai/providers/compare/kb10-v0.2.63...kb10-v0.2.64) (2026-12-12)


### Bug Fixes

* **kb10:** budget model output from retrieval and ingest requests ([#309](https://github.com/kicksideai/providers/issues/309)) ([eb0fc4a](https://github.com/kicksideai/providers/commit/eb0fc4a4a98fa274fecfede553ecec4ee959c85a))

## [0.2.63](https://github.com/kicksideai/providers/compare/kb10-v0.2.62...kb10-v0.2.63) (2026-12-10)


### Bug Fixes

* **kb10:** declare digest projection debounce fields ([#294](https://github.com/kicksideai/providers/issues/294)) ([706d064](https://github.com/kicksideai/providers/commit/706d0649ec23a7d182c2528634c78ba0e4c01b11))

## [0.2.62](https://github.com/kicksideai/providers/compare/kb10-v0.2.61...kb10-v0.2.62) (2026-12-09)


### Features

* sync nested Drive folders and show paths ([#264](https://github.com/kicksideai/providers/issues/264)) ([135dc91](https://github.com/kicksideai/providers/commit/135dc91a57ff79b79741c7068a454c4a71e0be6a))

## [0.2.61](https://github.com/kicksideai/providers/compare/kb10-v0.2.60...kb10-v0.2.61) (2026-12-07)


### Bug Fixes

* preserve admitted authority for KB maintenance ([#279](https://github.com/kicksideai/providers/issues/279)) ([3593d22](https://github.com/kicksideai/providers/commit/3593d22c26063da55f3e6b3b613fd8e928ba70cf))
* show stopped indexing ahead of queued work ([#280](https://github.com/kicksideai/providers/issues/280)) ([ceb19fb](https://github.com/kicksideai/providers/commit/ceb19fb7ce97afe596b42d358ff8482ad59848b9))

## [0.2.60](https://github.com/kicksideai/providers/compare/kb10-v0.2.59...kb10-v0.2.60) (2026-12-05)


### Features

* **kb10:** expose contextual prefix coverage ([#261](https://github.com/kicksideai/providers/issues/261)) ([c76c3da](https://github.com/kicksideai/providers/commit/c76c3dabcc5fed7b41515f8c9889c0cb814fb290))

## [0.2.59](https://github.com/kicksideai/providers/compare/kb10-v0.2.58...kb10-v0.2.59) (2026-12-04)


### Bug Fixes

* **kb10:** preserve source lineage for upload deletes ([#265](https://github.com/kicksideai/providers/issues/265)) ([4671699](https://github.com/kicksideai/providers/commit/46716990394f385350571dfcf866c94cc21ca842))

## [0.2.58](https://github.com/kicksideai/providers/compare/kb10-v0.2.57...kb10-v0.2.58) (2026-11-28)


### Bug Fixes

* **ui:** adopt SDK 0.0.71 lifecycle helpers ([#122](https://github.com/kicksideai/providers/issues/122)) ([ff78052](https://github.com/kicksideai/providers/commit/ff78052d535c03ba6be92979f1792f475724b8e0))

## [0.2.57](https://github.com/kicksideai/providers/compare/kb10-v0.2.56...kb10-v0.2.57) (2026-11-28)


### Bug Fixes

* **kb10:** restore schema on explicit migration rollback ([#254](https://github.com/kicksideai/providers/issues/254)) ([fc165c2](https://github.com/kicksideai/providers/commit/fc165c2bb1668784ecbfb7a2c0894af2ba42b687))
* **llm-ocr:** preserve page image errors and avoid resending invalid PDFs ([#250](https://github.com/kicksideai/providers/issues/250)) ([77e0df9](https://github.com/kicksideai/providers/commit/77e0df943d3aff2dfdbee9fefdf44f58c548cda8))

## [0.2.56](https://github.com/kicksideai/providers/compare/kb10-v0.2.55...kb10-v0.2.56) (2026-11-23)


### Bug Fixes

* **kb10:** distinguish pending indexing from an empty library ([#244](https://github.com/kicksideai/providers/issues/244)) ([62eeb8b](https://github.com/kicksideai/providers/commit/62eeb8b834676543405181227f8a77ca117e8120))

## [0.2.55](https://github.com/kicksideai/providers/compare/kb10-v0.2.54...kb10-v0.2.55) (2026-11-22)


### Bug Fixes

* **kb10:** preserve SQLite graph node identifiers ([#241](https://github.com/kicksideai/providers/issues/241)) ([18175cc](https://github.com/kicksideai/providers/commit/18175cc347d085bfb70abea21ef20c16782d4eaa))

## [0.2.54](https://github.com/kicksideai/providers/compare/kb10-v0.2.53...kb10-v0.2.54) (2026-11-22)


### Bug Fixes

* **kb10:** preserve curated document categorization ([#239](https://github.com/kicksideai/providers/issues/239)) ([03dbf2e](https://github.com/kicksideai/providers/commit/03dbf2e5a109b50fe5f283a03bb6abaa9ef3d3a6))

## [0.2.53](https://github.com/kicksideai/providers/compare/kb10-v0.2.52...kb10-v0.2.53) (2026-11-22)


### Bug Fixes

* **kb10:** preserve curated relationships in concept merges ([5fe1907](https://github.com/kicksideai/providers/commit/5fe19076c2f4e0c4e4fc51744863677438ff593d))

## [0.2.52](https://github.com/kicksideai/providers/compare/kb10-v0.2.51...kb10-v0.2.52) (2026-11-22)


### Bug Fixes

* **kb10:** walk maintenance records in bounded node ID order ([07480aa](https://github.com/kicksideai/providers/commit/07480aa8b735536c33214d64b6c1f824596fa1ae))

## [0.2.51](https://github.com/kicksideai/providers/compare/kb10-v0.2.50...kb10-v0.2.51) (2026-11-22)


### Bug Fixes

* **kb10:** reject node writes to deleted stores ([#232](https://github.com/kicksideai/providers/issues/232)) ([cf9707d](https://github.com/kicksideai/providers/commit/cf9707d235a4d3af5f0c2ad1724053fa57f57db7))

## [0.2.50](https://github.com/kicksideai/providers/compare/kb10-v0.2.49...kb10-v0.2.50) (2026-11-22)


### Bug Fixes

* **kb10:** acknowledge ordinary source prefixes before the deadline ([#224](https://github.com/kicksideai/providers/issues/224)) ([3a2fa3b](https://github.com/kicksideai/providers/commit/3a2fa3b03372c348324aec246c5d93048fb5dd43))

## [0.2.49](https://github.com/kicksideai/providers/compare/kb10-v0.2.48...kb10-v0.2.49) (2026-11-22)


### Bug Fixes

* **kb10:** read SurveyKB totals from the store ([#225](https://github.com/kicksideai/providers/issues/225)) ([4872ad7](https://github.com/kicksideai/providers/commit/4872ad7495d676c99c3ab074474bb9cf35f49fde))

## [0.2.48](https://github.com/kicksideai/providers/compare/kb10-v0.2.47...kb10-v0.2.48) (2026-11-21)


### Bug Fixes

* **kb10:** publish slow source pages in complete prefixes ([#222](https://github.com/kicksideai/providers/issues/222)) ([86244e8](https://github.com/kicksideai/providers/commit/86244e8d136e6d8f2c92e109320acb5ae13d14e5))

## [0.2.47](https://github.com/kicksideai/providers/compare/kb10-v0.2.46...kb10-v0.2.47) (2026-11-21)


### Bug Fixes

* **kb10:** preserve legacy empty answer settings ([#220](https://github.com/kicksideai/providers/issues/220)) ([7ea94b0](https://github.com/kicksideai/providers/commit/7ea94b06ed567e990c97c8a56c7a6c46b19f0164))

## [0.2.46](https://github.com/kicksideai/providers/compare/kb10-v0.2.45...kb10-v0.2.46) (2026-11-21)


### Bug Fixes

* **kb10:** settle shared source fan-out with its cursor ([f577a0d](https://github.com/kicksideai/providers/commit/f577a0d463cdce0c97ccc5ab0f122fa7c7354770))

## [0.2.45](https://github.com/kicksideai/providers/compare/kb10-v0.2.44...kb10-v0.2.45) (2026-11-21)


### Performance Improvements

* **kb10:** seek export pages by store and row key ([#215](https://github.com/kicksideai/providers/issues/215)) ([757947b](https://github.com/kicksideai/providers/commit/757947bcf264cbd07da2c45a5b226dd218bef1f0))

## [0.2.44](https://github.com/kicksideai/providers/compare/kb10-v0.2.43...kb10-v0.2.44) (2026-11-21)


### Bug Fixes

* **kb10:** commit ordinary source fan-out atomically ([#213](https://github.com/kicksideai/providers/issues/213)) ([388d3bd](https://github.com/kicksideai/providers/commit/388d3bd6fa6c993f058d8eb830b051b07c3f20b4))

## [0.2.43](https://github.com/kicksideai/providers/compare/kb10-v0.2.42...kb10-v0.2.43) (2026-11-21)


### Features

* **kb10:** expose publication materialization outcomes ([ca0b0b2](https://github.com/kicksideai/providers/commit/ca0b0b2734f1017e3d9702c210467424dea34bef))


### Bug Fixes

* **kb10:** bind Activity lookups in SQL order ([d1b143a](https://github.com/kicksideai/providers/commit/d1b143a92de39e458b1e58a53173160f9b2a0eb3))

## [0.2.42](https://github.com/kicksideai/providers/compare/kb10-v0.2.41...kb10-v0.2.42) (2026-11-20)


### Features

* **kb10:** retry failed document indexing ([#208](https://github.com/kicksideai/providers/issues/208)) ([3137835](https://github.com/kicksideai/providers/commit/31378353e89256b9094b01fde6f2aada637f272e))

## [0.2.41](https://github.com/kicksideai/providers/compare/kb10-v0.2.40...kb10-v0.2.41) (2026-11-20)


### Bug Fixes

* **kb10:** preserve UTF-8 in fallback summaries ([#206](https://github.com/kicksideai/providers/issues/206)) ([b62d94c](https://github.com/kicksideai/providers/commit/b62d94ce76db3b124bac3da6ba20493a884e3e13))

## [0.2.40](https://github.com/kicksideai/providers/compare/kb10-v0.2.39...kb10-v0.2.40) (2026-11-20)


### Bug Fixes

* **kb10:** recover installed source publications across retries ([#204](https://github.com/kicksideai/providers/issues/204)) ([d6b87a8](https://github.com/kicksideai/providers/commit/d6b87a884685ed6cd775cf9dc9ef578d4adc2b8e))

## [0.2.39](https://github.com/kicksideai/providers/compare/kb10-v0.2.38...kb10-v0.2.39) (2026-11-20)


### Performance Improvements

* **kb10:** bound escaped spreadsheet cell splitting ([#202](https://github.com/kicksideai/providers/issues/202)) ([176dc75](https://github.com/kicksideai/providers/commit/176dc7560dc8960edda4004ca4a5f7d3c7507bef))

## [0.2.38](https://github.com/kicksideai/providers/compare/kb10-v0.2.37...kb10-v0.2.38) (2026-11-20)


### Bug Fixes

* **kb10:** finalize resumed source pages with an empty tail ([#199](https://github.com/kicksideai/providers/issues/199)) ([c6843f7](https://github.com/kicksideai/providers/commit/c6843f70aba13c68c5bedbf63648ce72f30a24c2))

## [0.2.37](https://github.com/kicksideai/providers/compare/kb10-v0.2.36...kb10-v0.2.37) (2026-11-20)


### Bug Fixes

* **kb10:** finalize productive pages with an empty source tail ([c082f82](https://github.com/kicksideai/providers/commit/c082f82cfc43944897e5ec87c376631cd82fc51c))

## [0.2.36](https://github.com/kicksideai/providers/compare/kb10-v0.2.35...kb10-v0.2.36) (2026-11-20)


### Bug Fixes

* **kb10:** reject verified immutable upload corruption ([2d1bf93](https://github.com/kicksideai/providers/commit/2d1bf93d52c56f964db90d0738ec4b5d26665a29))

## [0.2.35](https://github.com/kicksideai/providers/compare/kb10-v0.2.34...kb10-v0.2.35) (2026-11-20)


### Bug Fixes

* **kb10:** identify failed sources and show indexing errors ([#192](https://github.com/kicksideai/providers/issues/192)) ([1206f81](https://github.com/kicksideai/providers/commit/1206f81ee70f81881c17ce8dae358f047627f51f))

## [0.2.34](https://github.com/kicksideai/providers/compare/kb10-v0.2.33...kb10-v0.2.34) (2026-11-20)


### Bug Fixes

* **kb10:** keep source maps out of production bundles ([1639469](https://github.com/kicksideai/providers/commit/16394691684a90f552c35d016148addcc63bffaf))

## [0.2.33](https://github.com/kicksideai/providers/compare/kb10-v0.2.32...kb10-v0.2.33) (2026-11-19)


### Bug Fixes

* **kb10:** clear the document link after its deletion is accepted ([#186](https://github.com/kicksideai/providers/issues/186)) ([dc23cb8](https://github.com/kicksideai/providers/commit/dc23cb883e5e18fd0e8c03f2f2539c094b75ce91))

## [0.2.32](https://github.com/kicksideai/providers/compare/kb10-v0.2.31...kb10-v0.2.32) (2026-11-19)


### Bug Fixes

* **kb10:** surface batch upload failures in the library drawer ([#182](https://github.com/kicksideai/providers/issues/182)) ([4d74641](https://github.com/kicksideai/providers/commit/4d74641c2437a0439c3dd44a583b92ddbffc9e97))

## [0.2.31](https://github.com/kicksideai/providers/compare/kb10-v0.2.30...kb10-v0.2.31) (2026-11-19)


### Bug Fixes

* **kb10:** retry a rejected embedding provider instead of invalidating the source ([#178](https://github.com/kicksideai/providers/issues/178)) ([522d1f5](https://github.com/kicksideai/providers/commit/522d1f52c335f196dd5ef192be623afbbd48c066))

## [0.2.30](https://github.com/kicksideai/providers/compare/kb10-v0.2.29...kb10-v0.2.30) (2026-11-19)


### Bug Fixes

* **kb10:** compare upload publication when materializing deletes ([#175](https://github.com/kicksideai/providers/issues/175)) ([5d42e1f](https://github.com/kicksideai/providers/commit/5d42e1f1d4355e9940a8062d88e2dc60f3a920ca))

## [0.2.29](https://github.com/kicksideai/providers/compare/kb10-v0.2.28...kb10-v0.2.29) (2026-11-19)


### Bug Fixes

* **kb10:** retry individual files in Knowledge uploads ([#171](https://github.com/kicksideai/providers/issues/171)) ([e675d08](https://github.com/kicksideai/providers/commit/e675d0871b1f993cbd0417ddc02ce62cb6afad7f))

## [0.2.28](https://github.com/kicksideai/providers/compare/kb10-v0.2.27...kb10-v0.2.28) (2026-11-19)


### Bug Fixes

* **kb10:** retain queued sources through dependency outages ([#168](https://github.com/kicksideai/providers/issues/168)) ([e9b5476](https://github.com/kicksideai/providers/commit/e9b5476bc134528c28e069d5accc9ddbebbda7b1))

## [0.2.27](https://github.com/kicksideai/providers/compare/kb10-v0.2.26...kb10-v0.2.27) (2026-11-19)


### Bug Fixes

* **kb10:** serve complete owned store statistics ([#166](https://github.com/kicksideai/providers/issues/166)) ([a99d910](https://github.com/kicksideai/providers/commit/a99d910eb07c94254d37a2e0e803117f2ebbd809))

## [0.2.26](https://github.com/kicksideai/providers/compare/kb10-v0.2.25...kb10-v0.2.26) (2026-11-19)


### Bug Fixes

* **kb10:** count committed document populations from the store ([#164](https://github.com/kicksideai/providers/issues/164)) ([f52abd2](https://github.com/kicksideai/providers/commit/f52abd2a552ec21e99efae71ad60525c110e3c50))

## [0.2.25](https://github.com/kicksideai/providers/compare/kb10-v0.2.24...kb10-v0.2.25) (2026-11-19)


### Features

* **kb10:** offer re-ingest for selected uploads ([#157](https://github.com/kicksideai/providers/issues/157)) ([6a3ed0e](https://github.com/kicksideai/providers/commit/6a3ed0e74cf383be648baad1b8aa9f581b1133e6))

## [0.2.24](https://github.com/kicksideai/providers/compare/kb10-v0.2.23...kb10-v0.2.24) (2026-11-19)


### Bug Fixes

* **kb10:** read browse pages and totals in one snapshot ([#155](https://github.com/kicksideai/providers/issues/155)) ([fded628](https://github.com/kicksideai/providers/commit/fded628e484b503d20c3a557ac29dbf820b8d040))

## [0.2.23](https://github.com/kicksideai/providers/compare/kb10-v0.2.22...kb10-v0.2.23) (2026-11-19)


### Performance Improvements

* **kb10:** bound and resume spreadsheet planning ([1f5a249](https://github.com/kicksideai/providers/commit/1f5a249750abaf41adb3c6d38f2fed9bc1dff774))

## [0.2.22](https://github.com/kicksideai/providers/compare/kb10-v0.2.21...kb10-v0.2.22) (2026-11-19)


### Features

* **kb10:** commit source checkpoint outcomes atomically ([#150](https://github.com/kicksideai/providers/issues/150)) ([e12ab60](https://github.com/kicksideai/providers/commit/e12ab60060e3ccf868e61da393680a5342c810e9))


### Bug Fixes

* **kb10:** isolate metadata by projection target ([0cc4483](https://github.com/kicksideai/providers/commit/0cc4483cbcc06f361bc12f98704fa2b088a85739))
* **kb10:** narrow the optional HyDE model before querying ([0257949](https://github.com/kicksideai/providers/commit/02579497994c778c913f1e63f73efc9ed639d3cb))
* **kb10:** scope metadata and digest to the projection target ([9f5e8e7](https://github.com/kicksideai/providers/commit/9f5e8e7b5531d5f9011f4f470bb69fb1bf56fef4))

## [0.2.21](https://github.com/kicksideai/providers/compare/kb10-v0.2.20...kb10-v0.2.21) (2026-11-19)


### Features

* **kb10:** checkpoint canonical source ingestion ([#147](https://github.com/kicksideai/providers/issues/147)) ([bca2b2d](https://github.com/kicksideai/providers/commit/bca2b2dec7ac3763e8d15128fd154c885159e061))

## [0.2.20](https://github.com/kicksideai/providers/compare/kb10-v0.2.19...kb10-v0.2.20) (2026-11-19)


### Features

* **kb10:** show indexing progress on the knowledge base page ([#130](https://github.com/kicksideai/providers/issues/130)) ([1d0f167](https://github.com/kicksideai/providers/commit/1d0f167a7b77fcdd2ab12971975d70ced72d7bda))

## [0.2.19](https://github.com/kicksideai/providers/compare/kb10-v0.2.18...kb10-v0.2.19) (2026-11-19)


### Bug Fixes

* **kb10:** accept documents with long internal whitespace ([#132](https://github.com/kicksideai/providers/issues/132)) ([69f0007](https://github.com/kicksideai/providers/commit/69f000781ceb56acd802b11a619d6b9f22de90ba))
* **kb10:** keep contextual embedding off after saving ([10b5d79](https://github.com/kicksideai/providers/commit/10b5d796414daf366a866eb0ef2dc7b58af6e7b8))
* **kb10:** keep contextual embedding off after saving ([#131](https://github.com/kicksideai/providers/issues/131)) ([10b5d79](https://github.com/kicksideai/providers/commit/10b5d796414daf366a866eb0ef2dc7b58af6e7b8))
* **kb10:** show query results in the Ask panel ([#133](https://github.com/kicksideai/providers/issues/133)) ([70efa23](https://github.com/kicksideai/providers/commit/70efa236082d8cc53da077a9dfb8caa2bc602c91))

## [0.2.18](https://github.com/kicksideai/providers/compare/kb10-v0.2.17...kb10-v0.2.18) (2026-11-19)


### Bug Fixes

* **kb10:** keep document deletion separate from selection ([#145](https://github.com/kicksideai/providers/issues/145)) ([ea2e37b](https://github.com/kicksideai/providers/commit/ea2e37bcc02e128cf2f476da4d4952216de1f8a1))
* **kb10:** preserve document addresses and scope source bindings ([#137](https://github.com/kicksideai/providers/issues/137)) ([decb36e](https://github.com/kicksideai/providers/commit/decb36e93c1fbcc956f025be30dd8cc4781ba1b1))
* **kb10:** resolve replacement scope from document lineage ([#144](https://github.com/kicksideai/providers/issues/144)) ([a853a9c](https://github.com/kicksideai/providers/commit/a853a9c9fcde539f52c3774ffd6a1a16da8f7d41))

## [0.2.17](https://github.com/kicksideai/providers/compare/kb10-v0.2.16...kb10-v0.2.17) (2026-11-18)


### Bug Fixes

* **kb10:** admit owning secret operations without caller key access ([#110](https://github.com/kicksideai/providers/issues/110)) ([b46393b](https://github.com/kicksideai/providers/commit/b46393b1b03500aad9b1f886fe42b5dbc60bc107))

## [0.2.16](https://github.com/kicksideai/providers/compare/kb10-v0.2.15...kb10-v0.2.16) (2026-11-17)


### Bug Fixes

* preserve web component host contracts and eager bundles ([#73](https://github.com/kicksideai/providers/issues/73)) ([1a81d7c](https://github.com/kicksideai/providers/commit/1a81d7cfc40dc9b85e44705f3cf0e5ae4acde29a))

## [0.2.15](https://github.com/kicksideai/providers/compare/kb10-v0.2.14...kb10-v0.2.15) (2026-11-12)


### Bug Fixes

* **kb10:** keep search available without an assigned analysis model ([#99](https://github.com/kicksideai/providers/issues/99)) ([a1b019c](https://github.com/kicksideai/providers/commit/a1b019cd2de3fad2969b916a6c7b8e6f25649b55))

## [0.2.14](https://github.com/kicksideai/providers/compare/kb10-v0.2.13...kb10-v0.2.14) (2026-11-10)


### Bug Fixes

* **kb10:** enable grounded answers for new knowledge bases ([#82](https://github.com/kicksideai/providers/issues/82)) ([aa443b3](https://github.com/kicksideai/providers/commit/aa443b34a78e2bc5c8749e8c7ba4f4ca7d64f8db))
* **kb10:** remove test files added outside the module's suite ([#92](https://github.com/kicksideai/providers/issues/92)) ([e4149e1](https://github.com/kicksideai/providers/commit/e4149e1637a1f139eae2e2bbef84980958548b8f))

## [0.2.13](https://github.com/kicksideai/providers/compare/kb10-v0.2.12...kb10-v0.2.13) (2026-11-10)


### Bug Fixes

* **kb10:** index retrieval nodes without indexing source bodies ([#83](https://github.com/kicksideai/providers/issues/83)) ([5fa877c](https://github.com/kicksideai/providers/commit/5fa877c4d8f87e7cfd871f333c8a0b1845987fe9))

## [0.2.12](https://github.com/kicksideai/providers/compare/kb10-v0.2.11...kb10-v0.2.12) (2026-11-09)


### Bug Fixes

* **providers:** clarify knowledge search and Atlassian picker controls ([#80](https://github.com/kicksideai/providers/issues/80)) ([e610bea](https://github.com/kicksideai/providers/commit/e610bea71e9ee30baf719d7797ccfa4d7001e037))

## [0.2.11](https://github.com/kicksideai/providers/compare/kb10-v0.2.10...kb10-v0.2.11) (2026-11-08)


### Bug Fixes

* **kb10:** render each knowledge base setting once in the create dialog ([#75](https://github.com/kicksideai/providers/issues/75)) ([ff0848e](https://github.com/kicksideai/providers/commit/ff0848ee38ab66bc0b3cadf3dfeab64bc9727940))

## [0.2.10](https://github.com/kicksideai/providers/compare/kb10-v0.2.9...kb10-v0.2.10) (2026-11-06)


### Features

* **memory:** typed long-term memory configured by the Memory trait ([#53](https://github.com/kicksideai/providers/issues/53)) ([9e5d646](https://github.com/kicksideai/providers/commit/9e5d6468593148ab57ae1b7bfe856b518aaec16f))

## [0.2.9](https://github.com/kicksideai/providers/compare/kb10-v0.2.8...kb10-v0.2.9) (2026-10-27)


### Features

* **kb10:** page and slide locators on document chunks ([d37d276](https://github.com/kicksideai/providers/commit/d37d27648e6a9b3df28c3abb7dac4bc93b242d26))
* **kb10:** page and slide locators on document chunks ([2feca6f](https://github.com/kicksideai/providers/commit/2feca6f013ba41d2ee1f23575b63ef8ff1c1f0b1))


### Bug Fixes

* **kb10:** use storage-aware URLs for original documents ([#49](https://github.com/kicksideai/providers/issues/49)) ([8123ab3](https://github.com/kicksideai/providers/commit/8123ab3e966e70457b43160286fc7a96269e8568))

## [0.2.8](https://github.com/kicksideai/providers/compare/kb10-v0.2.7...kb10-v0.2.8) (2026-10-23)


### Bug Fixes

* **kb10:** bound document analysis strategies ([#39](https://github.com/kicksideai/providers/issues/39)) ([08d91c1](https://github.com/kicksideai/providers/commit/08d91c12f6f5df58acfb359414651c91f17e16ce))

## [0.2.7](https://github.com/kicksideai/providers/compare/kb10-v0.2.6...kb10-v0.2.7) (2026-10-23)


### Bug Fixes

* **kb10:** align engine query configuration declarations ([1025025](https://github.com/kicksideai/providers/commit/1025025106d5938a3beedfee20854a5e49a9d99c))
* **kb10:** consume owner upload status notifications ([48cc24f](https://github.com/kicksideai/providers/commit/48cc24f525b37ed23d6349cf8da7e62bea7ad59f))
* **kb10:** read omitted content from its artifact ([#20](https://github.com/kicksideai/providers/issues/20)) ([2947dc9](https://github.com/kicksideai/providers/commit/2947dc9a881d2e0b6a88cb6eeaf6ee5f7b7f2097))
* **kb10:** report failed resummarization work ([8963413](https://github.com/kicksideai/providers/commit/896341365be353d44baeb3dfbecaa4d874eaec97))
* **kb10:** return errors for missing deletion identities ([f3ab687](https://github.com/kicksideai/providers/commit/f3ab6873d7e396a315e587c0b5be60c51fc8846d))

## 0.2.6 (2026-10-17)

- Refresh packaged module descriptions and documentation.

## 0.2.2 (2026-10-09)

- Shows the Ask controls only when the knowledge base can answer; the query function no longer shadows the answer capability (c9a7a595).

## 0.2.1 (2026-10-08)

- Preserve retrieval observations and tuning state when installing or updating the knowledge-base schema.

## 0.2.0 (2026-10-08)

- fix(kb10): document analysis admits only the identities of the summaries it was shown (7c123443)
- fix: preserve native result bounds and refresh selected model limits (b9dc370d)
- fix: bound agent tool results and derive model checkpoint budgets (ff050198)
- fix(kb10): HyDE and embedding model failures surface as classified errors through the shared model_failure library (71c821ba)
- fix(kb10): model call failures in query ranking surface as an unavailable upstream (ba3d8c8f)
- chore: refresh locks to latest published dependencies (8f6ec35e)
- fix: bind Security in provider hosts and inspect supplied configs (88d42b29)
- build: rebuild bundles from source (1696370e)
- chore: refresh locks to latest published dependencies (61715074)
- Add selectable module access policies and native scope tests (5ae4742d)
- fix(kb10): resolve Knowledge through the latest Hub version (49b3a46f)
- Preserve typed KB lifecycle cleanup errors and resume fenced stores (4fdb14ca)
- test: declare local siblings and refresh provider harness dependencies (38657c34)
- fix(kb10): preserve UTF-8 across bounded retrieval text (4dba7c10)
- feat(kb10): declare default-off HyDE and bounded retrieval tuning (136b42c6)
- Reuse parser context and batch document persistence (7645cd6c)
- Resolve KB maintenance status by queue identity and resource (155bf5f2)
- Declare KB maintenance triggers and propagate export directory errors (4f73b0fd)
- fix(release): retain published provider snapshot metadata and locks (b70f940e)
- fix(kb10): import reports an unreadable store part instead of indexing a failed read (77630717)
- fix(kb10): return portable store read errors and prove maintenance wiring (7823312d)

## 0.1.49

Current published Hub version.

## 0.1.47

Current published Hub version.
