# Agent instructions

## Module Wikipedia, documentation & contracts

* **Canonical Module Wikipedia:** Read [`kicksideai/docs/building-modules/canonical-handbook.md`](https://github.com/kicksideai/docs/blob/main/building-modules/canonical-handbook.md) (including the Connection and Provider Blueprint) and [`building-modules/connections-and-integrations.md`](https://github.com/kicksideai/docs/blob/main/building-modules/connections-and-integrations.md) before designing or modifying providers, connections, or MCP tools.
* **In-app & MCP documentation tools:** Inside KickSide, read docs via `ListDocs` / `ReadDoc` (`kickside/docs`) and live `kb10` Wiki knowledge bases via `ListWikiPages` / `ReadWikiPage` / `GetWikiLinks`.
* **Module Hub READMEs & repo contracts:** Every publishable module in `.github/modules.json` must declare `readme: file://README.md` on its `ns.definition` and ship a non-empty user-facing `src/README.md`, verified by `node --test scripts/repo-contracts.test.mjs` (`scripts/module-readmes.mjs`).
* **Zero Python (`.py`) policy:** Author tooling, checks, fixtures, and tests in **Lua** and **Node.js 22 (`.mjs`)** only. Never add `.py` files.
* **Core provider invariants:** Declare `meta.public: true` on public traits/tools and `mcp.preset` where applicable; split read vs write traits (`state.read` / `state.write`); enforce SSRF `https:443` guards and strip `Authorization` on cross-host redirects; enumerate exact entry IDs in least-privilege `security.policy` rules (never wildcard `*`); bind SQL nulls with `sql.as.null()` and test SQLite + PostgreSQL; handle transient Raft errors on `CONSISTENT` state calls; use `@kickside/ui-kit` tokens (`--kx-*` / `--p-*`); keep SPDX headers intact and use Release Please generic markers.

## Commits and pull requests

* Write each commit message and each pull request title in the [Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/) format: `<type>[optional scope]: <description>`.
* Use one of these types: `feat`, `fix`, `perf`, `revert`, `docs`, `refactor`, `test`, `build`, `ci`, `chore`, `style`.
* Use the module directory name as the scope when the change is in one module. Example: `fix(<module>): keep the event order during replay`.
* For a breaking change, put `!` after the type or scope, or add a `BREAKING CHANGE:` footer.
* When you squash-merge a pull request, its title becomes the commit message. Keep the title in the same format.

## Releases

* [Release Please](https://github.com/googleapis/release-please) reads the commit messages on `main` to find the next version and to write the changelog. It opens one release pull request, and a merge of that pull request makes the tags and the GitHub releases.
* Do not change `CHANGELOG.md`, `version.txt`, or `.release-please-manifest.json` manually. Release Please changes them.
