<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# kickside/figma

First-class KickSide connector for the **Figma REST API v1** (Design Review, Files, Frames/Nodes, Comments, Components, Image Exports, Syncs, and Webhooks v2).

## Capabilities

- **Dual Authentication**: Canonical Figma OAuth 2.0 (`kickside.figma.oauth:provider`) using modern granular scopes (`current_user:read`, `file_content:read`, `file_metadata:read`, `file_comments:read`, `projects:read`, `team_library_content:read`, `library_assets:read`, plus optional `file_versions:read`, `file_comments:write`, `webhooks:read`) with persisted refresh tokens, AND Personal Access Token connections (`kickside.figma.connection:connection`) using `X-Figma-Token`.
- **Typed Client Contract (`kickside.figma:client`)**: 10 read operations (`get_me`, `list_team_projects`, `list_project_files`, `get_file`, `get_file_nodes`, `get_file_metadata`, `list_file_comments`, `list_file_versions`, `list_team_components`, `get_file_images`), 3 approval-gated write operations (`post_comment`, `delete_comment`, `add_comment_reaction`), secret-isolated `verify_webhook_passcode`, and pure metadata-only `normalize_webhook_payload`.
- **Curated Agent Traits & MCP Presets**: `figma_reader` (`preset.reader`), `figma_reviewer` (`preset.reviewer`), and `figma_operator` (`preset.operator`) backed by exact-ID `reader_tools`, `reviewer_tools`, and `operator_tools` policies.
- **Pullable Data Sources (`kickside.data:pullable`)**: `figma_project_files`, `figma_file_comments`, and `figma_team_components`, each with `reconcile.pull_keys`.
- **Writable Comment Sink (`kickside.data:writable`)**: `figma_comment` (`delivery: at_most_once`, `operations: { upsert: {} }`, `dest_ref` noop parity, `allowed_file_keys` enforcement).
- **Hardened Security**: Read-only default, `allowed_file_keys` allowlisting, bounded `depth` default (`2`), strict `https://api.figma.com:443/v(1|2)/` SSRF pinning, fail-closed `reply.url` origin+path verification, 10 MiB body cap, complete 5xx suppression, `capacity_http.wrap` rate-limit handling, and constant-time Webhooks v2 passcode verification.

## Verification

```bash
make -C figma lockrefresh
make -C figma lint
make -C figma test
make -C figma test-pg
```
