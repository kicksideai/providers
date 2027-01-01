# Changelog

## [0.1.40](https://github.com/kicksideai/providers/compare/discord-v0.1.39...discord-v0.1.40) (2027-01-01)


### Bug Fixes

* **discord,slack,telegram:** run updated connection code without a restart ([#591](https://github.com/kicksideai/providers/issues/591)) ([079e436](https://github.com/kicksideai/providers/commit/079e43652131382feba964ef06951705784e1f06))

## [0.1.39](https://github.com/kicksideai/providers/compare/discord-v0.1.38...discord-v0.1.39) (2027-01-01)


### Bug Fixes

* **discord,slack:** give the live connection ten seconds to open ([#588](https://github.com/kicksideai/providers/issues/588)) ([c4561f4](https://github.com/kicksideai/providers/commit/c4561f4bc151f2bea8b1c03b81252e3e72039188))

## [0.1.38](https://github.com/kicksideai/providers/compare/discord-v0.1.37...discord-v0.1.38) (2026-12-30)


### Bug Fixes

* **discord,telegram,teams,airtable,webscout,wordpress:** remediate Wave 3 security and contract audit findings ([#530](https://github.com/kicksideai/providers/issues/530)) ([3f98ab3](https://github.com/kicksideai/providers/commit/3f98ab31e890a5a206ae435bbcbe758b398682a7))
* **discord:** deliver fresh edits on the next sync and keep Discord's error details ([#566](https://github.com/kicksideai/providers/issues/566)) ([1e37ac9](https://github.com/kicksideai/providers/commit/1e37ac92936eab0d2cecfb827189e873675b2c82))
* **google,slack,notion,stripe,github,atlassian,simplefin,discord:** list every synced item before cleanup ([#557](https://github.com/kicksideai/providers/issues/557)) ([3c5a216](https://github.com/kicksideai/providers/commit/3c5a216c2391e8dbee7e30ef3b5ea9983d5f9df0))
* **providers:** redact 5xx HTTP errors, declare resource value_kind/private metadata, and enforce repo contract guards ([#488](https://github.com/kicksideai/providers/issues/488)) ([415736c](https://github.com/kicksideai/providers/commit/415736cd256c24129ea0f0d0093bbe2b7e233fc0))
* **telegram,discord,slack,microsoft,notion,teams,google,wordpress,mail-ses:** keep released behaviour for existing installations ([#562](https://github.com/kicksideai/providers/issues/562)) ([24ff3cd](https://github.com/kicksideai/providers/commit/24ff3cd16416f9187db52d8ef33b6060170fbcc6))

## [0.1.37](https://github.com/kicksideai/providers/compare/discord-v0.1.36...discord-v0.1.37) (2026-12-25)


### Features

* **connections:** polish setup forms and mark technical schema fields advanced ([#465](https://github.com/kicksideai/providers/issues/465)) ([9cf3163](https://github.com/kicksideai/providers/commit/9cf3163d79cacccb187197302aa97dbc010b7ee1))


### Bug Fixes

* **providers:** retry transient raft errors during singleton claim ([#453](https://github.com/kicksideai/providers/issues/453)) ([74c11cd](https://github.com/kicksideai/providers/commit/74c11cd2293c4ff1e4bbe2a3616fd81d332a2eb2))

## [0.1.36](https://github.com/kicksideai/providers/compare/discord-v0.1.35...discord-v0.1.36) (2026-12-24)


### Features

* **discord:** addressed messages, allowed channels and file messages ([#403](https://github.com/kicksideai/providers/issues/403)) ([a1a9fdf](https://github.com/kicksideai/providers/commit/a1a9fdfd10a9378173e2304a153e8f9eeddd6175))
* **discord:** ask before write tools run ([#360](https://github.com/kicksideai/providers/issues/360)) ([767545b](https://github.com/kicksideai/providers/commit/767545b55cc8682e9113d573598f7826f7b4bf21))


### Bug Fixes

* **providers:** add bounded standby backoff on repeated MONITOR_DOWN ([#437](https://github.com/kicksideai/providers/issues/437)) ([8ccaecb](https://github.com/kicksideai/providers/commit/8ccaecbb0b55c4d7950003f87a7b724014f111b4))
* **providers:** connections follow the sharing rights: View reads, Edit writes ([3c11eeb](https://github.com/kicksideai/providers/commit/3c11eeb1ed72d6d87097b9bab2716290b0768127))
* **providers:** standby monitor loops for CONSISTENT singletons and EVENTUAL dataflow policy ([#432](https://github.com/kicksideai/providers/issues/432)) ([23d0658](https://github.com/kicksideai/providers/commit/23d0658a18941cd2266ca63422668d9b7d8a7829))
* **providers:** Writing through a shared connection needs "Edit this item"; ask the owner of the connection. ([f8dc88f](https://github.com/kicksideai/providers/commit/f8dc88f4ce7fa0248efb8b55c93309a3aea1eeef))
* **providers:** Writing through a shared connection needs "Edit this item"; ask the owner of the connection. ([4189276](https://github.com/kicksideai/providers/commit/41892764c24d4e71697d22ec267407643dcb1baf))

## [0.1.35](https://github.com/kicksideai/providers/compare/discord-v0.1.34...discord-v0.1.35) (2026-12-22)


### Bug Fixes

* each module's description says what a person can do with it ([#381](https://github.com/kicksideai/providers/issues/381)) ([efd8d9b](https://github.com/kicksideai/providers/commit/efd8d9b7fd1554d77891a110b2b9c68829f13b9c))

## [0.1.34](https://github.com/kicksideai/providers/compare/discord-v0.1.33...discord-v0.1.34) (2026-12-21)


### Bug Fixes

* Discord, Slack and Telegram declare the migration version their listeners wait with ([#380](https://github.com/kicksideai/providers/issues/380)) ([4787636](https://github.com/kicksideai/providers/commit/47876364a527ec79313c76d5292034bcda53f48d))

## [0.1.33](https://github.com/kicksideai/providers/compare/discord-v0.1.32...discord-v0.1.33) (2026-12-19)


### Bug Fixes

* discord, telegram and slack hubs wait for the component migrations ([#342](https://github.com/kicksideai/providers/issues/342)) ([e926c28](https://github.com/kicksideai/providers/commit/e926c2863397f1a2958938c629c15e64038fa328))

## [0.1.32](https://github.com/kicksideai/providers/compare/discord-v0.1.31...discord-v0.1.32) (2026-12-15)


### Bug Fixes

* report DM replies that fail to send ([#327](https://github.com/kicksideai/providers/issues/327)) ([1301b15](https://github.com/kicksideai/providers/commit/1301b15d70113982eb8e50c6e4ad5fb09dc74702))

## [0.1.31](https://github.com/kicksideai/providers/compare/discord-v0.1.30...discord-v0.1.31) (2026-12-15)


### Bug Fixes

* **discord:** resume the gateway session after a reconnect ([#325](https://github.com/kicksideai/providers/issues/325)) ([1d907b3](https://github.com/kicksideai/providers/commit/1d907b36e7bd20f61074feccbd2ab8eb1d2a51ac))

## [0.1.30](https://github.com/kicksideai/providers/compare/discord-v0.1.29...discord-v0.1.30) (2026-12-12)


### Bug Fixes

* keep credentials out of provider failure reports ([#305](https://github.com/kicksideai/providers/issues/305)) ([6edfba3](https://github.com/kicksideai/providers/commit/6edfba305b11ce110744c030a3629d3a7de8ff8d))

## [0.1.29](https://github.com/kicksideai/providers/compare/discord-v0.1.28...discord-v0.1.29) (2026-11-19)


### Bug Fixes

* require compatible encrypted provider dependencies ([#173](https://github.com/kicksideai/providers/issues/173)) ([508276b](https://github.com/kicksideai/providers/commit/508276b3183236b644609b48eae680e671fa6b89))

## [0.1.28](https://github.com/kicksideai/providers/compare/discord-v0.1.27...discord-v0.1.28) (2026-11-19)


### Bug Fixes

* trim text without pattern backtracking ([#134](https://github.com/kicksideai/providers/issues/134)) ([c8189a8](https://github.com/kicksideai/providers/commit/c8189a834b10bee5832d9c67fbe32d12c0c2acad))

## [0.1.27](https://github.com/kicksideai/providers/compare/discord-v0.1.26...discord-v0.1.27) (2026-11-18)


### Bug Fixes

* declare encrypted provider credentials and trusted runtime access ([#105](https://github.com/kicksideai/providers/issues/105)) ([42cab0e](https://github.com/kicksideai/providers/commit/42cab0e6f4ddd00da4d56e3d2ab48b18cabe41ba))

## [0.1.26](https://github.com/kicksideai/providers/compare/discord-v0.1.25...discord-v0.1.26) (2026-11-15)


### Bug Fixes

* resolve messaging credentials inside provider workers ([#104](https://github.com/kicksideai/providers/issues/104)) ([fadff22](https://github.com/kicksideai/providers/commit/fadff22fd2b817fd75c79a7a3a5cc5877659449f))

## [0.1.25](https://github.com/kicksideai/providers/compare/discord-v0.1.24...discord-v0.1.25) (2026-11-06)


### Features

* **memory:** typed long-term memory configured by the Memory trait ([#53](https://github.com/kicksideai/providers/issues/53)) ([9e5d646](https://github.com/kicksideai/providers/commit/9e5d6468593148ab57ae1b7bfe856b518aaec16f))

## [0.1.24](https://github.com/kicksideai/providers/compare/discord-v0.1.23...discord-v0.1.24) (2026-10-24)


### Bug Fixes

* **providers:** declare Connection capability floors ([#45](https://github.com/kicksideai/providers/issues/45)) ([84c3562](https://github.com/kicksideai/providers/commit/84c3562b06d6c4fe18b2a43be7eac01fab32b814))

## [0.1.23](https://github.com/kicksideai/providers/compare/discord-v0.1.22...discord-v0.1.23) (2026-10-23)


### Bug Fixes

* **discord:** narrow captured transport rows ([e7529df](https://github.com/kicksideai/providers/commit/e7529df219fc319cf649d378ea7c7c883ca81dbc))

## [0.1.22](https://github.com/kicksideai/providers/compare/discord-v0.1.21...discord-v0.1.22) (2026-10-23)


### Bug Fixes

* **discord:** dedupe retried posts with an enforced nonce ([a3425a6](https://github.com/kicksideai/providers/commit/a3425a6ebf313072132885b2337a12facf3c3759))

## 0.1.19 (2026-10-09)

- Honor connection capacity at canonical provider transports (7c19888b)

## 0.1.18 (2026-10-08)

- fix: preserve native result bounds and refresh selected model limits (b9dc370d)
- fix: bound agent tool results and derive model checkpoint budgets (ff050198)
- fix: bind Security in provider hosts and inspect supplied configs (88d42b29)
- chore: refresh locks to latest published dependencies (61715074)
- Add selectable module access policies and native scope tests (5ae4742d)
- Use the shared authorized reader for Discord status metadata (8f21e319)
- test: declare local siblings and refresh provider harness dependencies (38657c34)
- Verify gateway grants against stored Discord connection identity (d880c68c)
- test(discord): preserve gateway constructor supervision contracts (5af2fc3d)
- fix(discord): retain and recover supervised gateway worker failures (43ffa975)
- fix(discord): register and discover the gateway in one process scope (daa53510)
- fix(discord): reconcile gateway workers on connection lifecycle changes (61aa60a1)
- Retry failed gateway admission without terminating the shared supervisor (1a76f3b1)
- fix(discord): declare optional warning results and complete the health fixture connection (41cfa5dc)
- fix(release): retain published provider snapshot metadata and locks (b70f940e)
- fix(discord): scope the gateway runtime-meta grant to Discord connection components (7091b143)
- fix(discord): keep the gateway running without MESSAGE CONTENT and surface a typed warning (48ee8008)
- fix(discord): per-message routing outcomes never write connection health (ed268711)
- test(providers): prove host-bound services and harness integrity (af18c937)
- Fix Discord responder ingress and expose typed connection failures (6fcfd385)

## 0.1.17

Current published Hub version.

## 0.1.16

Current published Hub version.
