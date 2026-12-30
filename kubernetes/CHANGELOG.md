# Changelog

## [0.1.6](https://github.com/kicksideai/providers/compare/kubernetes-v0.1.4...kubernetes-v0.1.6) (2026-12-30)


### Bug Fixes

* **kubernetes:** module access covers the connection test ([8b7a253](https://github.com/kicksideai/providers/commit/8b7a253c65e8181959b589fdafcafc951e0fab1b))

## [0.1.4](https://github.com/kicksideai/providers/compare/kubernetes-v0.1.3...kubernetes-v0.1.4) (2026-12-26)


### Bug Fixes

* **providers:** redact 5xx HTTP errors, declare resource value_kind/private metadata, and enforce repo contract guards ([#488](https://github.com/kicksideai/providers/issues/488)) ([415736c](https://github.com/kicksideai/providers/commit/415736cd256c24129ea0f0d0093bbe2b7e233fc0))
* **security:** resolve Scan [#2](https://github.com/kicksideai/providers/issues/2)A findings in webscout, teams, kubernetes, kb10, and OAuth env vars ([#494](https://github.com/kicksideai/providers/issues/494)) ([aaf6e38](https://github.com/kicksideai/providers/commit/aaf6e382256c8ea92de1a845ec7de79601a1a01e))
* **teams,kubernetes,sso-github,webscout-brave,provider-text:** enforce JWKS verification, tighten origin/SSRF guards, and attach private egress deny policies ([#493](https://github.com/kicksideai/providers/issues/493)) ([9b4038c](https://github.com/kicksideai/providers/commit/9b4038cd9f32662c10bcb086398787da505aa5cd))

## [0.1.3](https://github.com/kicksideai/providers/compare/kubernetes-v0.1.2...kubernetes-v0.1.3) (2026-12-25)


### Bug Fixes

* **providers:** restore canonical host defaults on ns.requirement entries for backward-compatible installation ([#486](https://github.com/kicksideai/providers/issues/486)) ([9f6760b](https://github.com/kicksideai/providers/commit/9f6760b32e75a4b4f53fa9fc8a32cec36a252533))

## [0.1.2](https://github.com/kicksideai/providers/compare/kubernetes-v0.1.1...kubernetes-v0.1.2) (2026-12-25)


### Bug Fixes

* **providers:** remove hardcoded app targets/defaults, redact 5xx responses, and preserve Telegram polling errors ([#484](https://github.com/kicksideai/providers/issues/484)) ([ed196ab](https://github.com/kicksideai/providers/commit/ed196ab628b81b5338715e7a145547da08e03eda))

## [0.1.1](https://github.com/kicksideai/providers/compare/kubernetes-v0.1.0...kubernetes-v0.1.1) (2026-12-25)


### Features

* **connections:** finish Kubernetes connection, unify bespoke connect UIs, and migrate all provider icons to offline tabler glyphs ([#473](https://github.com/kicksideai/providers/issues/473)) ([897238a](https://github.com/kicksideai/providers/commit/897238ab48905d2474cb17ae1b090c5611578b78))

## 0.1.0 (2026-12-25)


### Features

* **kubernetes:** add public Kubernetes provider with guided setup UI ([#468](https://github.com/kicksideai/providers/issues/468)) ([b8e054d](https://github.com/kicksideai/providers/commit/b8e054d502f3be546c4e38bc37f42d42bb01d9b2))
