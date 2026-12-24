<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# kickside/kb10

Document and graph knowledge storage, embeddings, and durable ingestion bindings.

The Knowledge base onboarding profile installs KB10 as a separate module. On an existing host, open **System → Modules** and check the installed version of `kickside/kb10` when updating the engine.

## Quick start

In **System → Modules**, select the package from the Wippy Hub and review its
requirements. For CLI dependency setup, run from the host application directory:

```sh
wippy add kickside/kb10
wippy install
```

Apply host bindings and migrations through the application install plan.
Bind the knowledge store contract and configure the model and embedding capabilities required by the installed knowledge workflows.

## Requirements

Use the Wippy runtime pinned by the [repository CI](https://github.com/kicksideai/providers/blob/main/.github/workflows/ci.yml)
when reproducing its validation, and satisfy the module's declared dependency
minimums.
The standalone harness uses SQLite and declares a PostgreSQL test profile.
Frontend development also uses Node.js 22, npm, and Make.

## Development

From this module directory:

```sh
make lockrefresh
make lint
make test
make test WIPPY_TEST_ARGS="--profile postgres --set vars.pg_database=kickside_readme_test"
```

Create a dedicated PostgreSQL database before the profile run and drop it
afterward. Set the `pg_host`, `pg_port`, `pg_username`, and `pg_password`
variables in the harness configuration for your test server.
Edit frontend source under `ui/` and run `make build` from this directory;
commit regenerated tracked assets with the source.

## Ingestion after an extractor outage

KB10 0.2.38 fixes a case where a source page indexes a document, then stops
when the next extraction is temporarily unavailable. If the remaining source
later yields no documents, the worker still requests digest and treatment for
the KBs that received content. When all extractions are empty and there is no
prior work to finalize, the worker requests neither digest nor treatment.

This recovery applies when the worker returned its completed part of the
page.

A Core registered checkpoint lets a public source projection commit a filtered input for multiple
local destinations with its fold, graph changes, finalizers and cursor. Register
the projection with `prefetch_events`, an input filter and multiple distinct
`target_kb_ids`. Core, Jobs and KB10 must share the same configured database
resource. Explicitly re-register an existing projection to enable this path at
its current position. [Core checkpoint contract](https://github.com/kicksideai/kickside/pull/865)

Placement requests use the live enrichment service after the checkpoint
commits. Physically separate databases and durable placement delivery are
tracked in [Providers #170](https://github.com/kicksideai/providers/issues/170).

## Chunk enrichment budget

During indexing, KB10 can ask a model to add context to chunks that lack a
prefix. The default per-document budget is eight batches of 32 chunks, so up
to 256 chunks can receive generated context. Chunks beyond the budget are
still embedded and searchable. A chunk that already has a prefix keeps it
without using the model budget.

KB10 reads `chunk_enrichment_batch_size` (1–64) and
`max_chunk_enrichment_batches` (0–100) from the knowledge base's engine
configuration. A materialization worker can override these settings. With
32 chunks per batch, 1,352 chunks without prefixes need 43 batches for full
coverage. Increasing the budget permits more model calls during indexing.
A model failure can still leave chunks without a generated prefix.

## Original document delivery

A reader with KB READ access can open the original file attached to a document.
KB10 resolves its stored upload reference through Uploads. For S3-backed files,
Uploads returns a signed object URL. For local files, it returns a tokenized
Uploads URL. Request a fresh URL when the current one expires.

## Retrieval optimization

Raw question embeddings remain the default for new and existing knowledge bases.
The create and edit settings expose retrieval options under **Ask**.

- **Rerank candidates** controls the number of passages sent when **Rerank results** is enabled in Single-shot mode. It defaults to 40, including for existing bases, and accepts 1 to 100. KB10 reserves 64 tokens plus 8 per candidate for the ordered positions and reduces the candidate count to fit the model's declared output limit. A failed rerank keeps the retrieval order and reports the outcome under `retrieval.rerank`.
- **Hypothetical answer retrieval** embeds a short generated passage alongside the question. KB10 sizes generation for the requested sentences and checks that the full passage fits the embedding model. An incomplete, oversized, or invalid passage uses the original question alone and reports the reason under `retrieval.hyde`.
- **Autonomous retrieval tuning** learns summary and query instructions from retrieval outcomes. Its interval defaults to 25 and accepts 5 to 500. The generation budget follows the proposal schema. Each attempt reads up to 16 summary excerpts of 350 bytes and 12 weak-query excerpts of 500 bytes. Opted-in KBs retain their latest 500 searches in the query log. The tuning interval advances when an analysis model is available.

A cut-off or invalid document-analysis answer keeps the original retrieval candidates and reports the reason under `retrieval.analysis`.

A tuning attempt requires WRITE access and checks it again after generation. A durable lease admits one attempt at a time. Settings saved during generation remain intact; changing the model, opt-in setting or standing prompts cancels the proposal. All text bounds preserve complete UTF-8 characters. The query response carries optional `retrieval` metadata with the strategy, tuning admission and outcome. Read-only callers see `requires_write` plus the typed refusal classification. A claimed tuning attempt records generation and persistence failures. A cut-off or invalid proposal keeps the search results and appears in `retrieval.tuning`. Successful tuning records its timestamp, rationale and evidence counts in `config.tuning`; the settings pane shows the last applied tuning.

Tuning updates guidance for future retrieval and ingestion. Existing documents, vectors and summaries remain in place; the existing maintenance actions regenerate them when requested.

## Use

Install with Knowledge and select an embedding model, then create a document or wiki knowledge base. For `summary_model` and `chunk_enrichment_model`, an omitted or empty value uses the engine default and `false` disables that model. On upgrade, KB10 converts previously stored empty summary and chunk enrichment settings to `false` to preserve generation behavior. Wiki offers Wiki and Graph views. Ingest through Knowledge’s content interfaces and inspect processing before query. KB10 owns materialization, retrieval, graph views, and maintenance. Knowledge owns base lifecycle and answer generation.

Search uses the named `analysis_model` for query analysis. Empty, false, and omitted settings leave analysis off. Reranking applies in Single-shot mode. Agentic mode retains the stored reranking preference for use when switching back.

When an explicit analysis class has no enabled models, search returns plain matches and `retrieval.analysis = { status: "unavailable", reason: "no_models_for_class", model: "<configured class>" }` with `retrieval.strategy = "plain"`. HyDE and autonomous tuning stay inactive when Search has no available model. Catalog lookup failures still surface as errors. Knowledge uses Fast for Ask when `analysis_model` is omitted or empty. With `analysis_model: false` or an unassigned Fast class, Ask returns ranked passages with an explanation.

### Agent tools

Tool names link to their input/output schemas. Capabilities and the caller’s
resource access determine which tools are available.

| Tool | Selection and paging inputs |
| --- | --- |
| [`BrowseTree`](https://github.com/kicksideai/providers/blob/main/kb10/src/graph/_index.yaml) | See the operation schema |
| [`CreateConcept`](https://github.com/kicksideai/providers/blob/main/kb10/src/graph/_index.yaml) | See the operation schema |
| [`AttachDocument`](https://github.com/kicksideai/providers/blob/main/kb10/src/graph/_index.yaml) | See the operation schema |
| [`MoveDocument`](https://github.com/kicksideai/providers/blob/main/kb10/src/graph/_index.yaml) | See the operation schema |
| [`MergeConcept`](https://github.com/kicksideai/providers/blob/main/kb10/src/graph/_index.yaml) | See the operation schema |
| [`GetConceptDocuments`](https://github.com/kicksideai/providers/blob/main/kb10/src/graph/_index.yaml) | `limit`, `offset` |
| [`GetKBNode`](https://github.com/kicksideai/providers/blob/main/kb10/src/traits/_index.yaml) | See the operation schema |
| [`BrowseKB`](https://github.com/kicksideai/providers/blob/main/kb10/src/traits/_index.yaml) | `limit`, `offset` |
| [`TraverseKBGraph`](https://github.com/kicksideai/providers/blob/main/kb10/src/traits/_index.yaml) | `limit` |
| [`SurveyKB`](https://github.com/kicksideai/providers/blob/main/kb10/src/traits/_index.yaml) | `limit` |
| [`ListWikiPages`](https://github.com/kicksideai/providers/blob/main/kb10/src/traits/_index.yaml) | `limit`, `offset` |
| [`ReadWikiPage`](https://github.com/kicksideai/providers/blob/main/kb10/src/traits/_index.yaml) | `page_id`, `section` |
| [`GetWikiLinks`](https://github.com/kicksideai/providers/blob/main/kb10/src/traits/_index.yaml) | `page_id`, `limit` |

Activate the `kickside.kb10.traits:wiki_reader` (**Wiki Reader**) capability to browse wiki page hierarchies, read pages or `#slug` sections, and follow links via `ListWikiPages`, `ReadWikiPage`, and `GetWikiLinks`.

### Host requirements

Bind these exact requirement IDs through the module’s dependency declaration
or Hub plan. Existing explicit bindings take precedence over defaults.

| Requirement | Declared default |
| --- | --- |
| [`kickside.kb10:api_router`](https://github.com/kicksideai/providers/blob/main/kb10/src/_index.yaml) | Host supplies the value |
| [`kickside.kb10:ui_server`](https://github.com/kicksideai/providers/blob/main/kb10/src/_index.yaml) | Host supplies the value |
| [`kickside.kb10:process_host`](https://github.com/kicksideai/providers/blob/main/kb10/src/_index.yaml) | Host supplies the value |
| [`kickside.kb10:target_db`](https://github.com/kicksideai/providers/blob/main/kb10/src/_index.yaml) | Host supplies the value |
| [`kickside.kb10.security:user_security_scope`](https://github.com/kicksideai/providers/blob/main/kb10/src/security/module_access/_index.yaml) | `kickside.security.groups:members` |

## Links

- [KickSide](https://kickside.ai)
- [Module authoring](https://github.com/kicksideai/docs/blob/main/building-modules/index.md)
- [Wippy documentation](https://wippy.ai)
- [Wippy Hub](https://hub.wippy.ai/kickside/kb10)

## License

[KickSide Community License 1.0](https://github.com/kicksideai/providers/blob/main/kb10/LICENSE). Vendored dependencies retain their own licenses.

## Shared UI chrome

The UI consumes `kickside/ui-kit` as a build input, separate from its runtime
module dependencies. `make ui-kit` resolves the current Hub package,
materializes `kickside.ui_kit:package_fs` under `ui/.wippy`, and installs the npm
workspace declared by `ui/package.json`. Build, dev, typecheck-ui and test-ui
prepare this input automatically. The UI imports tokens before shell, controls,
overlay and state styles; the local wrappers retain their component APIs.

For development against an unpublished ui-kit change, pack the shared package
and pass its absolute filename through the existing `UI_KIT_WAPP` input:

```sh
# In the kickside checkout's platform/ui-kit directory:
wippy update
wippy pack --embed kickside.ui_kit:package_fs "$UI_KIT_WAPP"
# In this module directory:
make ui-kit UI_KIT_WAPP="$UI_KIT_WAPP"
make typecheck-ui build test-ui UI_KIT_WAPP="$UI_KIT_WAPP"
```

The declared build dependency continues to resolve the published package.
