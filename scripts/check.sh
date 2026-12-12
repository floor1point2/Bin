#!/usr/bin/env bash
# Everything that can be checked without a disc: BinKit's tests, then a Debug build of the app.
#   scripts/check.sh
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
(cd BinKit && swift test 2>&1 | grep -E '✘|error:|Test run with')
scripts/build-bin.sh debug
