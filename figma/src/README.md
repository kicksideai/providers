<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# KickSide Figma Connector

Connect Figma workspaces, projects, design files, component libraries, and review threads to KickSide agents, MCP clients, and automation workflows.

## What This Module Provides

- **Figma OAuth 2.0 & Personal Access Token Connections**: Authorize with modern granular OAuth 2.0 scopes (automatic token refresh via `kickside/oauth`) or connect with a scoped Personal Access Token (`X-Figma-Token`).
- **Design Inspection & Handoff Tools**: Inspect user profile, team projects, project files, bounded file trees (default `depth = 2`), targeted frames/nodes, lightweight file metadata, review comments, version history, published team components, and PNG/JPG/SVG/PDF node render URLs.
- **Approval-Gated Design Review Actions**: Post comments and threaded replies, add emoji reactions, and delete authored comments — gated by `access_mode = read_write`, `ACCESS.WRITE`, human approval, `confirm: true`, and optional `allowed_file_keys` scoping.
- **Sync Sources & Comment Sink**: Stream project files (`figma_project_files`), file comments (`figma_file_comments`), and paginated team components (`figma_team_components`) with key reconciliation for comments and components, or deliver review comments via the at-most-once `figma_comment` sink.
- **Webhooks v2 Verification**: Verify Figma Webhooks v2 passcodes in constant time with zero outbound HTTP egress (`verify_webhook_passcode`) and normalize payloads safely (`normalize_webhook_payload`).
