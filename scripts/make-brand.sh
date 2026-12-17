#!/usr/bin/env bash
# Bin's brand images (scripts/brand/bin-brand.html), rendered with WebKit (scripts/brand/render.swift)
# into site/brand/: bin-card-1200x630.png (the site's link preview, og:image) and
# bin-github-1280x640.png (the repository's social preview: GitHub › Settings › General, uploaded by
# hand; GitHub has no API for it). Run it after changing the page. As Blit's and Rune's
# scripts/make-brand.sh.
#
#   scripts/make-brand.sh
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}

mkdir -p site/brand build
swiftc -O -o build/render-page scripts/brand/render.swift
render() {   # render <fragment> <width> <height> <output>
  build/render-page "scripts/brand/bin-brand.html#$1" "$2" "$3" "$4"   # at 2×, averaged down to exactly this size
  echo "==> $4 ($(sips -g pixelWidth -g pixelHeight "$4" | awk '/pixel/ {print $2}' | paste -sd x -))"
}
render card 1200 630 site/brand/bin-card-1200x630.png
render github 1280 640 site/brand/bin-github-1280x640.png
