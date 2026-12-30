# Changelog

## [0.1.23](https://github.com/kicksideai/providers/compare/sso-microsoft-v0.1.22...sso-microsoft-v0.1.23) (2026-12-30)


### Bug Fixes

* **providers:** keep module access as released, so an update leaves member credentials valid ([#570](https://github.com/kicksideai/providers/issues/570)) ([d86d22e](https://github.com/kicksideai/providers/commit/d86d22e531b30909cd92ce566055b45abe574aad))

## [0.1.22](https://github.com/kicksideai/providers/compare/sso-microsoft-v0.1.21...sso-microsoft-v0.1.22) (2026-12-30)


### Bug Fixes

* **code_execution,webscout,sso:** remediate Wave 6 security and contract audit findings ([#532](https://github.com/kicksideai/providers/issues/532)) ([cb200c7](https://github.com/kicksideai/providers/commit/cb200c770fec1833c6ab06464f4302fae764824c))
* **sso-github,sso-microsoft,sso-oidc:** sign in through the endpoints and issuer the installation declares ([#556](https://github.com/kicksideai/providers/issues/556)) ([b9d2d08](https://github.com/kicksideai/providers/commit/b9d2d08cf194bcca66ccd269e4f2cf8817a32792))

## [0.1.21](https://github.com/kicksideai/providers/compare/sso-microsoft-v0.1.20...sso-microsoft-v0.1.21) (2026-12-25)


### Features

* **connections:** finish Kubernetes connection, unify bespoke connect UIs, and migrate all provider icons to offline tabler glyphs ([#473](https://github.com/kicksideai/providers/issues/473)) ([897238a](https://github.com/kicksideai/providers/commit/897238ab48905d2474cb17ae1b090c5611578b78))

## [0.1.20](https://github.com/kicksideai/providers/compare/sso-microsoft-v0.1.19...sso-microsoft-v0.1.20) (2026-12-25)


### Bug Fixes

* **providers:** restrict secret settings reads, require HTTPS endpoints, and extend secret contract tests ([#466](https://github.com/kicksideai/providers/issues/466)) ([4462f3f](https://github.com/kicksideai/providers/commit/4462f3ff93c56d4a0faebb58c12b5e02362f62b1))
* **sso:** require the sign-in module that reads protected provider settings ([#469](https://github.com/kicksideai/providers/issues/469)) ([7069c2b](https://github.com/kicksideai/providers/commit/7069c2bcd35dc038c016a64a75432653c51473c2))

## [0.1.19](https://github.com/kicksideai/providers/compare/sso-microsoft-v0.1.18...sso-microsoft-v0.1.19) (2026-12-24)


### Bug Fixes

* **modules:** ship user-facing Hub READMEs and add contract guard ([#435](https://github.com/kicksideai/providers/issues/435)) ([60246b1](https://github.com/kicksideai/providers/commit/60246b1ffd74bf9c6157bf0cf197a7cb9e84e985))
* **sso:** clearer sign-in settings with setup steps ([#392](https://github.com/kicksideai/providers/issues/392)) ([4529a55](https://github.com/kicksideai/providers/commit/4529a5544425d74c412884fea3fb37326acc9333))

## [0.1.18](https://github.com/kicksideai/providers/compare/sso-microsoft-v0.1.17...sso-microsoft-v0.1.18) (2026-12-22)


### Bug Fixes

* each module's description says what a person can do with it ([#381](https://github.com/kicksideai/providers/issues/381)) ([efd8d9b](https://github.com/kicksideai/providers/commit/efd8d9b7fd1554d77891a110b2b9c68829f13b9c))
* **sso-microsoft:** set your own tenant ID, or send the optional claims email and xms_edov, for sign-in by email address ([fd3a235](https://github.com/kicksideai/providers/commit/fd3a2352bfad034fc7785466bcd9780bc4da107a))
* **sso-microsoft:** set your own tenant ID, or send the optional claims email and xms_edov, for sign-in by email address ([853ccd3](https://github.com/kicksideai/providers/commit/853ccd3b8b01ecc18f97098a7a36601bb348ef75))

## [0.1.17](https://github.com/kicksideai/providers/compare/sso-microsoft-v0.1.16...sso-microsoft-v0.1.17) (2026-12-11)


### Bug Fixes

* **sso:** publish seed bindings and connector operations ([#301](https://github.com/kicksideai/providers/issues/301)) ([ea6f455](https://github.com/kicksideai/providers/commit/ea6f455ceb47169875b863d761002e83ee66afe7))

## [0.1.16](https://github.com/kicksideai/providers/compare/sso-microsoft-v0.1.15...sso-microsoft-v0.1.16) (2026-11-06)


### Features

* **memory:** typed long-term memory configured by the Memory trait ([#53](https://github.com/kicksideai/providers/issues/53)) ([9e5d646](https://github.com/kicksideai/providers/commit/9e5d6468593148ab57ae1b7bfe856b518aaec16f))

## 0.1.15 (2026-10-17)

- Refresh packaged module descriptions and documentation.

## 0.1.11 (2026-10-08)

- Add selectable module access policies and native scope tests (5ae4742d)
- fix(release): retain published provider snapshot metadata and locks (b70f940e)

## 0.1.10

Current published Hub version.

## 0.1.9

Current published Hub version.
