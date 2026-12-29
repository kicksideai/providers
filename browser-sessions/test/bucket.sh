#!/usr/bin/env bash
# SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
# Runs the bucket suite with an S3 server in Docker that is there only for this test.
set -euo pipefail
name="browser-sessions-s3-test-$$"
trap 'docker rm -f "$name" >/dev/null 2>&1 || true' EXIT
docker run -d --name "$name" -p 127.0.0.1::8333 \
  chrislusf/seaweedfs@sha256:4e61d15fd35994cb1e43e1e553dff106794841fd9a99ade2fc8c8bfce4d7872d \
  server -s3 -dir=/data -volume.max=10 -master.volumeSizeLimitMB=32 -ip=127.0.0.1 -ip.bind=0.0.0.0 >/dev/null
endpoint="http://127.0.0.1:$(docker port "$name" 8333/tcp | awk -F: 'NR == 1 { print $NF }')"
curl --fail --silent --show-error --retry 20 --retry-all-errors --retry-delay 1 --max-time 5 -X PUT "$endpoint/browser-pictures-test" >/dev/null
cd "$(dirname "$0")"
"${WIPPY:-wippy}" test --profile bucket --set "vars.s3_endpoint=$endpoint" -o app:gateway:addr=:19345 bucket
