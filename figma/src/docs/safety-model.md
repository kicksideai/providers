<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# Figma Safety Model, File Allowlists, and Transport Hardening

`kickside/figma` enforces defense-in-depth across credential isolation, outbound HTTP pinning, file-key allowlists, bounded payloads, and approval-gated writes.

## Trust Boundary and Credential Isolation

- **No untrusted metadata**: Guardrails (`access_mode`, `allowed_file_keys`, `default_team_id`, `timeout_seconds`) and OAuth connection identity are never read from user-writable `public_meta`.
- **Manual PAT isolation**: Personal Access Token connections read credentials strictly from admin-protected `private_context`. A corrupted or whitespace-only `access_token` fails closed with `INVALID` and never falls through to OAuth.
- **OAuth authority verification**: OAuth connections verify `opened:get_info({})` on every call, confirming `provider == "figma"` and rejecting `needs_reauth` or `disabled` sessions. Transient database or consensus errors propagate cleanly as retryable failures.
- **Least-privilege secret settings**: Only `client_id`, `client_secret`, and `webhook_passcode` declare `read_access: admin`. Runtime tools, sources, and sinks attach `settings_read` (which never grants admin secret access). `settings_admin_read` is attached exclusively to `verify_webhook_passcode`, which carries zero outbound HTTP egress policies.

## Read-Only Default, Confirmation, and File Allowlists

- **Read-only by default**: Every Figma connection defaults to `access_mode = read_only`. Mutating tools (`figma_post_comment`, `figma_add_comment_reaction`, `figma_delete_comment`) and the `figma_comment` sink require `ACCESS.WRITE`, `access_mode = read_write`, human approval (`approval.required = true`), and explicit `confirm: true`.
- **File-key allowlisting (`allowed_file_keys`)**: When configured, every file read, node query, metadata lookup, version listing, comment listing, image export, comment mutation, source pull, and sink write checks the target `file_key` before sending any HTTP request. Project file listings and team component listings automatically filter out disallowed files.
- **Bounded file tree depth**: `figma_get_file` and `figma_get_file_nodes` default to `depth = 2` (allowed range `1` to `6`) so large design files remain well within the 10 MiB response body cap.

## Split Least-Privilege Tool Policies

Tool access is split into three exact-ID policies with zero wildcards and zero shadowing from `module_access`:

- `reader_tools` (`figma_reader` / `preset.reader`): 10 read-only inspection and image-export tools (`state.read`).
- `reviewer_tools` (`figma_reviewer` / `preset.reviewer`): all 10 read tools plus approval-gated `figma_post_comment` and `figma_add_comment_reaction` (`state.read`, `state.write`).
- `operator_tools` (`figma_operator` / `preset.operator`): full reviewer suite plus approval-gated `figma_delete_comment`.

## Transport and SSRF Hardening

- **Origin and path pinning**: Outbound HTTP is pinned at both Lua (`url_guard.lua`) and policy (`provider_http_egress_policy`) layers strictly to `https://api.figma.com:443/v1/...` and `/v2/...`.
- **Private, metadata, and redirect blocking**: Plain HTTP, non-443 ports, private/CGNAT/loopback/metadata IPs (including octal/hex/shorthand/integer IPv4 and RFC 4291 mapped/NAT64 IPv6), path traversal, 3xx redirects, missing `reply.url`, and cross-origin or cross-path response redirects fail closed.
- **Response integrity and redaction**: Responses are capped at 10 MiB, upstream 5xx bodies are completely suppressed, malformed 2xx JSON fails closed, rate limits flow through `capacity_http.wrap` honoring `Retry-After`, `X-Figma-Plan-Tier`, and `X-Figma-Rate-Limit-Type`, and error strings redact `Authorization`, `X-Figma-Token`, `Bearer`, `figd_`/`figu_`/`figr_` tokens, passcodes, and JWTs.
