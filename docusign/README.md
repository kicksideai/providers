<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# kickside/docusign

DocuSign eSignature REST API v2.1 connector module for KickSide (`kickside/docusign`).

## Overview

`kickside/docusign` provides:

- OAuth2 providers (`kickside.docusign.oauth:provider` for Production with `DOCUSIGN_CLIENT_ID`/`DOCUSIGN_CLIENT_SECRET` and `kickside.docusign.oauth:provider_demo` for Developer Demo with `DOCUSIGN_DEMO_CLIENT_ID`/`DOCUSIGN_DEMO_CLIENT_SECRET`) and validated workspace settings (`kickside.docusign.oauth`, including separate `default_account_id` and `demo_default_account_id`)
- Manual access-token connection binding (`kickside.docusign.connection:connection`) with pure `lifecycle.lua` (`get_status`, `delete`)
- Hardened `url_guard` and `api` transport with `capacity_http.wrap`, 10 MiB body cap, `3xx` refusal, `response.url` origin and path parity, `5xx` body suppression, and single 401 OAuth token refresh retry
- Typed `kickside.docusign:client` contract covering 7 read operations, 4 write operations, secret-isolated Connect HMAC-SHA256 signature verification, and metadata-only Connect payload normalization
- 3 agent traits (`docusign_reader`, `docusign_sender`, `docusign_operator`), 3 matching MCP presets, and exact-ID split `tool_access` policies
- 2 `kickside.data:pullable` sources (`docusign_envelopes`, `docusign_templates`) with `reconcile.pull_keys`
- 1 `kickside.data:writable` sink (`docusign_envelope`) with strict `dest_ref` idempotency and account parity

## Local Verification

```bash
make -C docusign lockrefresh
make -C docusign lint
make -C docusign test
make -C docusign test-pg WIPPY_TEST_ARGS="--set vars.pg_database=kickside_test_docusign --set vars.pg_host=127.0.0.1 --set vars.pg_port=5433"
```

See [src/README.md](src/README.md) and the bundled guides under `src/docs/` for full configuration and security documentation.
