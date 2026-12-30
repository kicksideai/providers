# Changelog

## [0.1.47](https://github.com/kicksideai/providers/compare/webscout-v0.1.46...webscout-v0.1.47) (2026-12-30)


### Bug Fixes

* **discord,telegram,teams,airtable,webscout,wordpress:** remediate Wave 3 security and contract audit findings ([#530](https://github.com/kicksideai/providers/issues/530)) ([3f98ab3](https://github.com/kicksideai/providers/commit/3f98ab31e890a5a206ae435bbcbe758b398682a7))

## [0.1.46](https://github.com/kicksideai/providers/compare/webscout-v0.1.45...webscout-v0.1.46) (2026-12-26)


### Bug Fixes

* **webscout:** deny cloud metadata egress on search providers for admin callers ([#507](https://github.com/kicksideai/providers/issues/507)) ([1d04ca3](https://github.com/kicksideai/providers/commit/1d04ca3c9fc317dbe6f2dd216ec5b694228a891d))

## [0.1.45](https://github.com/kicksideai/providers/compare/webscout-v0.1.44...webscout-v0.1.45) (2026-12-26)


### Bug Fixes

* **webscout:** rely on ambient private-IP policy for admin-configured search endpoints ([#501](https://github.com/kicksideai/providers/issues/501)) ([4d5f97c](https://github.com/kicksideai/providers/commit/4d5f97cf169945bd1fc38f43dfcc67ab3549841d))

## [0.1.44](https://github.com/kicksideai/providers/compare/webscout-v0.1.43...webscout-v0.1.44) (2026-12-26)


### Bug Fixes

* **security:** resolve Scan [#2](https://github.com/kicksideai/providers/issues/2)A findings in webscout, teams, kubernetes, kb10, and OAuth env vars ([#494](https://github.com/kicksideai/providers/issues/494)) ([aaf6e38](https://github.com/kicksideai/providers/commit/aaf6e382256c8ea92de1a845ec7de79601a1a01e))

## [0.1.43](https://github.com/kicksideai/providers/compare/webscout-v0.1.42...webscout-v0.1.43) (2026-12-25)


### Bug Fixes

* **providers:** restore canonical host defaults on ns.requirement entries for backward-compatible installation ([#486](https://github.com/kicksideai/providers/issues/486)) ([9f6760b](https://github.com/kicksideai/providers/commit/9f6760b32e75a4b4f53fa9fc8a32cec36a252533))

## [0.1.42](https://github.com/kicksideai/providers/compare/webscout-v0.1.41...webscout-v0.1.42) (2026-12-25)


### Bug Fixes

* **providers:** remove hardcoded app targets/defaults, redact 5xx responses, and preserve Telegram polling errors ([#484](https://github.com/kicksideai/providers/issues/484)) ([ed196ab](https://github.com/kicksideai/providers/commit/ed196ab628b81b5338715e7a145547da08e03eda))
* **webscout:** redact Google engine ID on search errors and align prospect_context input schema ([#483](https://github.com/kicksideai/providers/issues/483)) ([a15cb67](https://github.com/kicksideai/providers/commit/a15cb67fa4977326fbc0c87671633cccd0fcd8f0))

## [0.1.41](https://github.com/kicksideai/providers/compare/webscout-v0.1.40...webscout-v0.1.41) (2026-12-25)


### Bug Fixes

* **providers:** restrict secret settings reads, require HTTPS endpoints, and extend secret contract tests ([#466](https://github.com/kicksideai/providers/issues/466)) ([4462f3f](https://github.com/kicksideai/providers/commit/4462f3ff93c56d4a0faebb58c12b5e02362f62b1))
* **simplefin,webscout,mcp-client:** add outbound private-address deny policies and request bounds ([#460](https://github.com/kicksideai/providers/issues/460)) ([d2e9a90](https://github.com/kicksideai/providers/commit/d2e9a90490e54ea58544db29ae286061c9b0cf60))

## [0.1.40](https://github.com/kicksideai/providers/compare/webscout-v0.1.39...webscout-v0.1.40) (2026-12-24)


### Features

* **webscout:** let the caller limit how much of a page comes back ([#341](https://github.com/kicksideai/providers/issues/341)) ([0263c67](https://github.com/kicksideai/providers/commit/0263c673fd2c3f9b5e8d5b55b77bfff200c85aca))

## [0.1.39](https://github.com/kicksideai/providers/compare/webscout-v0.1.38...webscout-v0.1.39) (2026-12-22)


### Bug Fixes

* each module's description says what a person can do with it ([#381](https://github.com/kicksideai/providers/issues/381)) ([efd8d9b](https://github.com/kicksideai/providers/commit/efd8d9b7fd1554d77891a110b2b9c68829f13b9c))

## [0.1.38](https://github.com/kicksideai/providers/compare/webscout-v0.1.37...webscout-v0.1.38) (2026-12-13)


### Bug Fixes

* address provider audit findings ([#320](https://github.com/kicksideai/providers/issues/320)) ([c8051de](https://github.com/kicksideai/providers/commit/c8051de07ecd02bd4c24e21d24163b8e0439ce0a))

## [0.1.37](https://github.com/kicksideai/providers/compare/webscout-v0.1.36...webscout-v0.1.37) (2026-12-12)


### Bug Fixes

* keep credentials out of provider failure reports ([#305](https://github.com/kicksideai/providers/issues/305)) ([6edfba3](https://github.com/kicksideai/providers/commit/6edfba305b11ce110744c030a3629d3a7de8ff8d))

## [0.1.36](https://github.com/kicksideai/providers/compare/webscout-v0.1.35...webscout-v0.1.36) (2026-11-19)


### Bug Fixes

* trim text without pattern backtracking ([#134](https://github.com/kicksideai/providers/issues/134)) ([c8189a8](https://github.com/kicksideai/providers/commit/c8189a834b10bee5832d9c67fbe32d12c0c2acad))

## [0.1.35](https://github.com/kicksideai/providers/compare/webscout-v0.1.34...webscout-v0.1.35) (2026-11-06)


### Features

* **memory:** typed long-term memory configured by the Memory trait ([#53](https://github.com/kicksideai/providers/issues/53)) ([9e5d646](https://github.com/kicksideai/providers/commit/9e5d6468593148ab57ae1b7bfe856b518aaec16f))

## [0.1.34](https://github.com/kicksideai/providers/compare/webscout-v0.1.33...webscout-v0.1.34) (2026-10-24)


### Bug Fixes

* **providers:** declare Connection capability floors ([#45](https://github.com/kicksideai/providers/issues/45)) ([84c3562](https://github.com/kicksideai/providers/commit/84c3562b06d6c4fe18b2a43be7eac01fab32b814))

## 0.1.33 (2026-10-17)

- Declare registry entry requirements with value_kind and default bindings.

## 0.1.30 (2026-10-08)

- fix: preserve native result bounds and refresh selected model limits (b9dc370d)
- fix: bound agent tool results and derive model checkpoint budgets (ff050198)
- fix: bind Security in provider hosts and inspect supplied configs (88d42b29)
- chore: refresh locks to latest published dependencies (61715074)
- Add selectable module access policies and native scope tests (5ae4742d)
- Derive Webscout link expectations from the fixture origin (375daad4)
- test: declare local siblings and refresh provider harness dependencies (38657c34)
- fix(release): retain published provider snapshot metadata and locks (b70f940e)
- test(webscout): cover agent calls with URL and query defaults (e6c8dcff)

## 0.1.29

Current published Hub version.

## 0.1.28

Current published Hub version.
