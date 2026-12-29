<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# Browser sessions

The source of the KickSide module `kickside/browser-sessions`. The README and the guides for its users are in [src/README.md](src/README.md) and [src/docs](src/docs/guides).

## Test

```sh
make setup verify       # types, page, SQLite, and the packed module: run it before a release
make lint test          # SQLite
make test-pg            # PostgreSQL
make test-other-store   # an app that names its own store
make test-restart       # a restart with the same key, with another key and with no key
make test-bucket        # Docker: the pictures in an S3 bucket
make test-chromium      # Docker: the page, the card, the steps for workflows and a made-up sign-in in real Chromium, before and after a restart
make ui                 # check, test and build the page
```
