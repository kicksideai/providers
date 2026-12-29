<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->

# Presigned staging for RunPod and external workers

Inline text tools (`S3GetObjectText`, `S3PutObjectText`) are intentionally bounded by `max_object_bytes` (default **10 MB**) and are designed for configuration files, manifests, JSONL slices, and markdown documents.

For large binary artifacts — datasets, GGUF/safetensors checkpoints, media files, or archive bundles transferred to or from **RunPod GPU pods**, CI runners, or external workers — use **time-limited AWS SigV4 presigned URLs** (`S3PresignGetUrl` and `S3PresignPutUrl`).

## Why presigned URLs?

- **Zero credential distribution:** Workers never receive `access_key_id` or `secret_access_key`. They receive a single-object, single-method (`GET` or `PUT`) HTTPS URL that expires automatically.
- **Direct data-plane transfer:** Multi-gigabyte uploads and downloads stream directly between the worker and Cloudflare R2 / AWS S3 / MinIO without transiting the KickSide control plane.
- **Strict prefix & TTL bounds:** Every presigned URL is validated against `allowed_buckets`, `allowed_prefix`, and `max_presign_seconds` (default `3600`s, hard ceiling `86400`s).

## Example workflow: staging a dataset for a RunPod worker

1. **Generate a short-lived download URL** from a KickSide Workflow or agent with `s3_reader` (or via `kickside.s3:client`):
   ```lua
   local component = require("component")
   local s3, err = component.open(s3_conn_id, component.ACCESS.READ, "kickside.s3:client")
   local dl, dl_err = s3:presign_get_url({
       key = "datasets/eval-v3.tar.zst",
       expires_in = 900, -- 15 minutes
   })
   ```
2. **Generate a short-lived upload URL** for the worker's output checkpoint (requires `component.ACCESS.WRITE` and `access_mode = read_write`):
   ```lua
   local s3_rw, err = component.open(s3_conn_id, component.ACCESS.WRITE, "kickside.s3:client")
   local ul, ul_err = s3_rw:presign_put_url({
       key = "runs/run-42/metrics.json",
       expires_in = 1800, -- 30 minutes
   })
   ```
3. **Pass the presigned URLs to the worker** (for example via environment variables on a RunPod pod) so the worker fetches and uploads with standard `curl`:
   ```sh
   curl -fsSL "$DATASET_GET_URL" -o /workspace/eval-v3.tar.zst
   curl -fsSL -X PUT --upload-file /workspace/metrics.json "$METRICS_PUT_URL"
   ```

## Security checklist for presigned URLs

- Use the shortest practical `expires_in` (e.g. `300`–`1800` seconds).
- Scope the connection's `allowed_prefix` to a dedicated staging prefix (e.g. `staging/runpod/`).
- Treat presigned URLs as bearer capabilities for their TTL window; never log them into public channels.
