#!/usr/bin/env bash
# Builds the app into build/DerivedData, as Cue's scripts/build-cue.sh does, and makes sure it's the sources as
# they are: if any Swift source is newer than the app after the build, it builds again from a fresh build database.
# Debug is signed to run locally only; Release with the team's Apple Development certificate and the hardened
# runtime, as scripts/release.sh exports it with Developer ID.
#   scripts/build-bin.sh [debug|release]
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
CONFIG=$([[ ${1:-debug} == release ]] && echo Release || echo Debug)
APP=build/DerivedData/Build/Products/$CONFIG/Bin.app
BINARY=$APP/Contents/MacOS/$([[ $CONFIG == Debug ]] && echo Bin.debug.dylib || echo Bin)

# Never under a running copy: rewriting the app's binary under it crashes it (Cue, 2026-10-09).
if pgrep -f "$PWD/$APP/Contents/MacOS/Bin" >/dev/null; then
  echo "FAIL Bin is running from $APP: quit it before building"
  exit 1
fi

build() {
  xcodebuild -project Bin.xcodeproj -scheme Bin -configuration $CONFIG -derivedDataPath build/DerivedData \
    -destination "platform=macOS,arch=arm64" -quiet build
}

newer() { [[ -f $BINARY ]] || { echo Bin/BinApp.swift; return; }; find Bin BinKit/Sources -name '*.swift' -newer "$BINARY" 2>/dev/null; }

build
stale=$(newer)
if [[ -n $stale ]]; then
  echo "==> The app is older than $(echo "$stale" | wc -l | tr -d ' ') source file(s) ($(echo "$stale" | head -1)): building again"
  rm -f build/DerivedData/Build/Intermediates.noindex/XCBuildData/build.db
  build
  stale=$(newer)
  [[ -z $stale ]] || { echo "FAIL the build is still older than $(echo "$stale" | head -1); remove build/DerivedData"; exit 1; }
fi
echo "built $APP"
