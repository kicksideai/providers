# Changelog

## [0.2.19](https://github.com/kicksideai/providers/compare/telegram-v0.2.18...telegram-v0.2.19) (2027-01-01)


### Bug Fixes

* **discord,slack,telegram:** run updated connection code without a restart ([#591](https://github.com/kicksideai/providers/issues/591)) ([079e436](https://github.com/kicksideai/providers/commit/079e43652131382feba964ef06951705784e1f06))

## [0.2.18](https://github.com/kicksideai/providers/compare/telegram-v0.2.17...telegram-v0.2.18) (2026-12-30)


### Bug Fixes

* **discord,telegram,teams,airtable,webscout,wordpress:** remediate Wave 3 security and contract audit findings ([#530](https://github.com/kicksideai/providers/issues/530)) ([3f98ab3](https://github.com/kicksideai/providers/commit/3f98ab31e890a5a206ae435bbcbe758b398682a7))
* **telegram,discord,slack,microsoft,notion,teams,google,wordpress,mail-ses:** keep released behaviour for existing installations ([#562](https://github.com/kicksideai/providers/issues/562)) ([24ff3cd](https://github.com/kicksideai/providers/commit/24ff3cd16416f9187db52d8ef33b6060170fbcc6))

## [0.2.17](https://github.com/kicksideai/providers/compare/telegram-v0.2.16...telegram-v0.2.17) (2026-12-26)


### Bug Fixes

* **providers:** remove hardcoded app targets/defaults, redact 5xx responses, and preserve Telegram polling errors ([#484](https://github.com/kicksideai/providers/issues/484)) ([ed196ab](https://github.com/kicksideai/providers/commit/ed196ab628b81b5338715e7a145547da08e03eda))

## [0.2.16](https://github.com/kicksideai/providers/compare/telegram-v0.2.15...telegram-v0.2.16) (2026-12-25)


### Features

* **connections:** polish setup forms and mark technical schema fields advanced ([#465](https://github.com/kicksideai/providers/issues/465)) ([9cf3163](https://github.com/kicksideai/providers/commit/9cf3163d79cacccb187197302aa97dbc010b7ee1))


### Bug Fixes

* **providers:** retry transient raft errors during singleton claim ([#453](https://github.com/kicksideai/providers/issues/453)) ([74c11cd](https://github.com/kicksideai/providers/commit/74c11cd2293c4ff1e4bbe2a3616fd81d332a2eb2))

## [0.2.15](https://github.com/kicksideai/providers/compare/telegram-v0.2.14...telegram-v0.2.15) (2026-12-24)


### Features

* **telegram:** ask before write tools run ([#371](https://github.com/kicksideai/providers/issues/371)) ([4278383](https://github.com/kicksideai/providers/commit/42783830dc98cb3ef681b5a2eb063b820593ce0b))


### Bug Fixes

* **providers:** add bounded standby backoff on repeated MONITOR_DOWN ([#437](https://github.com/kicksideai/providers/issues/437)) ([8ccaecb](https://github.com/kicksideai/providers/commit/8ccaecbb0b55c4d7950003f87a7b724014f111b4))
* **providers:** connections follow the sharing rights: View reads, Edit writes ([3c11eeb](https://github.com/kicksideai/providers/commit/3c11eeb1ed72d6d87097b9bab2716290b0768127))
* **providers:** standby monitor loops for CONSISTENT singletons and EVENTUAL dataflow policy ([#432](https://github.com/kicksideai/providers/issues/432)) ([23d0658](https://github.com/kicksideai/providers/commit/23d0658a18941cd2266ca63422668d9b7d8a7829))
* **providers:** Writing through a shared connection needs "Edit this item"; ask the owner of the connection. ([f8dc88f](https://github.com/kicksideai/providers/commit/f8dc88f4ce7fa0248efb8b55c93309a3aea1eeef))
* **providers:** Writing through a shared connection needs "Edit this item"; ask the owner of the connection. ([4189276](https://github.com/kicksideai/providers/commit/41892764c24d4e71697d22ec267407643dcb1baf))

## [0.2.14](https://github.com/kicksideai/providers/compare/telegram-v0.2.13...telegram-v0.2.14) (2026-12-22)


### Bug Fixes

* each module's description says what a person can do with it ([#381](https://github.com/kicksideai/providers/issues/381)) ([efd8d9b](https://github.com/kicksideai/providers/commit/efd8d9b7fd1554d77891a110b2b9c68829f13b9c))

## [0.2.13](https://github.com/kicksideai/providers/compare/telegram-v0.2.12...telegram-v0.2.13) (2026-12-21)


### Bug Fixes

* Discord, Slack and Telegram declare the migration version their listeners wait with ([#380](https://github.com/kicksideai/providers/issues/380)) ([4787636](https://github.com/kicksideai/providers/commit/47876364a527ec79313c76d5292034bcda53f48d))

## [0.2.12](https://github.com/kicksideai/providers/compare/telegram-v0.2.11...telegram-v0.2.12) (2026-12-19)


### Bug Fixes

* discord, telegram and slack hubs wait for the component migrations ([#342](https://github.com/kicksideai/providers/issues/342)) ([e926c28](https://github.com/kicksideai/providers/commit/e926c2863397f1a2958938c629c15e64038fa328))

## [0.2.11](https://github.com/kicksideai/providers/compare/telegram-v0.2.10...telegram-v0.2.11) (2026-12-15)


### Bug Fixes

* report DM replies that fail to send ([#327](https://github.com/kicksideai/providers/issues/327)) ([1301b15](https://github.com/kicksideai/providers/commit/1301b15d70113982eb8e50c6e4ad5fb09dc74702))

## [0.2.10](https://github.com/kicksideai/providers/compare/telegram-v0.2.9...telegram-v0.2.10) (2026-11-19)


### Bug Fixes

* require compatible encrypted provider dependencies ([#173](https://github.com/kicksideai/providers/issues/173)) ([508276b](https://github.com/kicksideai/providers/commit/508276b3183236b644609b48eae680e671fa6b89))

## [0.2.9](https://github.com/kicksideai/providers/compare/telegram-v0.2.8...telegram-v0.2.9) (2026-11-19)


### Bug Fixes

* trim text without pattern backtracking ([#134](https://github.com/kicksideai/providers/issues/134)) ([c8189a8](https://github.com/kicksideai/providers/commit/c8189a834b10bee5832d9c67fbe32d12c0c2acad))

## [0.2.8](https://github.com/kicksideai/providers/compare/telegram-v0.2.7...telegram-v0.2.8) (2026-11-18)


### Bug Fixes

* declare encrypted provider credentials and trusted runtime access ([#105](https://github.com/kicksideai/providers/issues/105)) ([42cab0e](https://github.com/kicksideai/providers/commit/42cab0e6f4ddd00da4d56e3d2ab48b18cabe41ba))

## [0.2.7](https://github.com/kicksideai/providers/compare/telegram-v0.2.6...telegram-v0.2.7) (2026-11-15)


### Bug Fixes

* resolve messaging credentials inside provider workers ([#104](https://github.com/kicksideai/providers/issues/104)) ([fadff22](https://github.com/kicksideai/providers/commit/fadff22fd2b817fd75c79a7a3a5cc5877659449f))

## [0.2.6](https://github.com/kicksideai/providers/compare/telegram-v0.2.5...telegram-v0.2.6) (2026-11-06)


### Features

* **memory:** typed long-term memory configured by the Memory trait ([#53](https://github.com/kicksideai/providers/issues/53)) ([9e5d646](https://github.com/kicksideai/providers/commit/9e5d6468593148ab57ae1b7bfe856b518aaec16f))

## [0.2.5](https://github.com/kicksideai/providers/compare/telegram-v0.2.4...telegram-v0.2.5) (2026-10-24)


### Bug Fixes

* **providers:** declare Connection capability floors ([#45](https://github.com/kicksideai/providers/issues/45)) ([84c3562](https://github.com/kicksideai/providers/commit/84c3562b06d6c4fe18b2a43be7eac01fab32b814))

## 0.2.4 (2026-10-17)

- Refresh packaged module descriptions and documentation.

## 0.2.1 (2026-10-09)

- Honor connection capacity at canonical provider transports (7c19888b)

## 0.2.0 (2026-10-08)

- fix: preserve native result bounds and refresh selected model limits (b9dc370d)
- fix: bound agent tool results and derive model checkpoint budgets (ff050198)
- fix: bind Security in provider hosts and inspect supplied configs (88d42b29)
- chore: refresh locks to latest published dependencies (61715074)
- Add selectable module access policies and native scope tests (5ae4742d)
- test: declare local siblings and refresh provider harness dependencies (38657c34)
- test(telegram): prove metadata and binary downloads share retries (dae7f45e)
- fix(release): retain published provider snapshot metadata and locks (b70f940e)
- test(telegram): prove repeated credential redaction preserves failures (0f28b019)
- test(telegram): prove database startup is supplied by the host (e749086f)
- feat(telegram): converge writable messages through current contracts (84cfa51e)
- test(telegram): prove mixed message attachment references (db100333)

## 0.1.10

Current published Hub version.

## 0.1.9

Current published Hub version.
