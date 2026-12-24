<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# kickside/llm-ocr

Model-based transcription of rendered document pages and raster image uploads.

This module installs independently into a [KickSide](https://kickside.ai) host.

## Quick start

In **System → Modules**, select the package from the Wippy Hub and review its
requirements. For CLI dependency setup, run from the host application directory:

```sh
wippy add kickside/llm-ocr
wippy install
```

Apply host bindings and migrations through the application install plan.
Select the OCR model in the module settings. Rendered upload pages and stored raster image artifacts supply the images; the model provider supplies credentials.
Image OCR is enabled by default. It creates primary Markdown text and retains the original image artifact for preview and vision. Set `ocr_images` to false to keep image uploads source-only; `ocr_enabled` disables all OCR. SVG uploads remain source-only.

Embedded images in a text-bearing Office document remain figures. OCR preserves the
converter's primary body text even when the body is short. Empty Office documents and
sparse PDF page scans use the page-image transcription path.

## Requirements

Wippy 0.3.x; repository validation uses the latest stable Wippy release. Use current Hub dependencies
for the contracts declared by the module.
The standalone harness uses SQLite and declares a PostgreSQL test profile.
Development uses Make and the Wippy CLI.

The model picker requires Settings >=0.3.2 and Widgets >=0.1.52. Both are
declared package dependencies. Bind `kickside.widgets:ui_server` to the host's
UI server and `kickside.widgets:api_router` to its authenticated API router,
as the KickSide host does for its shared widgets. Model discovery uses the
host's Models API. These bindings configure the shared module; OCR does not
serve or duplicate picker assets.

The default test harness resolves Settings and Widgets from the Hub, so an
unpublished dependency cannot be hidden by an unversioned Settings checkout.
Pre-release source-pair qualification must use a separate explicit configuration.

## Development

From this module directory:

```sh
make lockrefresh
make lint
make test
(cd test && wippy test --profile postgres --set vars.pg_database=kickside_readme_test)
```

Create a dedicated PostgreSQL database before the profile run and drop it
afterward. Set the `pg_host`, `pg_port`, `pg_username`, and `pg_password`
variables in the harness configuration for your test server.

## Use

Install the OCR processor and PDF rasterizer requirements, configure the generation model, and upload a scanned or image-only document through Uploads. OCR processes selected pages; original content and derived artifacts stay owned by Uploads.

For a PDF page rejected before transcription, inspect its entry in `ocr_page_outcomes`. `unsupported_image_format` identifies an incompatible attachment. `image_too_large` includes the binary size, the available pixel dimensions and the budget the image was held to (`max_bytes`, `max_edge`). A page the rasterizer could not render carries the rasterizer's code (`render_failed`). When the model backend is unavailable (wippy/llm also reports a provider that refuses the request this way), the stage fails retriably with `failure = { code = "recognition_unavailable" }`, which the upload keeps once it stops retrying. A retry checks the current artifact before submitting it to the model.

When no model exists for the configured name or class, the stage succeeds and leaves the unread pages pending: the upload keeps the text it has and carries `ocr_error = "model_missing"`. Upload the file again once a model is set up.

For processing jobs, OCR reports progress through Jobs 0.1.83 or later before
each page batch. Each report uses the active execution's lease, and OCR stops
before the next batch if that lease has been revoked.

### Model request shape

Each page is sent as a system prompt, then a user message with the instruction text
followed by the image, with a 4000-token output limit. A model card that expects a
different request declares it in its `metadata.ocr` object; every field is optional:

| Field | Value |
| --- | --- |
| `system` | `false` sends no system message; text replaces the default system prompt |
| `prompt` | instruction text sent with the image |
| `image_first` | `true` sends the image before the instruction text |
| `output_limit` | positive integer output token limit |

A page whose generation stops at the output limit fails; its error detail carries the
output length and its last 2 KB.

A non-empty `ocr_prompt` setting takes precedence over the card's `prompt`. Each model
the LLM attempts, including class members and fallbacks, receives the request its own
card declares.
PaddleOCR-VL models expect the image first, the task prompt `OCR:`, and no system
message:

```json
{"ocr": {"system": false, "prompt": "OCR:", "image_first": true}}
```

A page whose OCR returns blank keeps its existing text and committed blank outcome; retrying the upload does not automatically transcribe that page again.
For documents without page markers, readable outcomes are saved with the replacement text; a retry transcribes pages whose successful OCR text is not yet stored.

## Links

- [KickSide](https://kickside.ai)
- [Module authoring](https://github.com/kicksideai/docs/blob/main/building-modules/index.md)
- [Wippy documentation](https://wippy.ai)
- [Wippy Hub](https://hub.wippy.ai/kickside/llm-ocr)

## License

[KickSide Community License 1.0](https://github.com/kicksideai/providers/blob/main/llm-ocr/LICENSE). Vendored dependencies retain their own licenses.
