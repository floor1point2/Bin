#!/usr/bin/env bash
# release.sh — builds Bin.app signed with Developer ID, notarizes it with Apple, staples the ticket and zips it;
# INSTALL=1 puts it in /Applications, PUBLISH=1 publishes it as an update on bin.floor1point2.com. From Cue's
# scripts/release.sh (itself Blit's by way of Rune's), deploying site/ with wrangler (wrangler.jsonc).
#
# What it needs, once (your steps: they're your account's):
#   - Xcode signed in to the team's account (Xcode › Settings › Accounts): the export signs with the team's
#     Developer ID certificate.
#   - Notary credentials in the Keychain, the family's (Blit's) profile:
#       xcrun notarytool store-credentials blit-notary --apple-id you@example.com --team-id F87BNUZAVJ
#   - For PUBLISH: the family's Sparkle key in this Mac's Keychain (Blit's, Sparkle's default account), which Cue's
#     and Rune's updates are signed with too; its public half is SUPublicEDKey in Support/Info.plist. And wrangler
#     logged in to the Cloudflare account with the Worker "bin" (wrangler.jsonc; bin.floor1point2.com).
#
# Usage:
#   scripts/release.sh                  # build, notarize, staple → build/release/
#   INSTALL=1 scripts/release.sh        # …then replace /Applications/Bin.app (quit Bin first)
#   SKIP_NOTARIZE=1 scripts/release.sh  # sign and export only
#   PUBLISH=1 NOTES="What changed" scripts/release.sh
#                                       # …then sign the zip with the family key, put it in site/downloads/ (under
#                                       # its own name for Sparkle, and as Bin.zip for the page's Download), write
#                                       # site/appcast.xml, deploy site/ to bin.floor1point2.com and commit the two
#   SITE_ONLY=1 scripts/release.sh      # redeploy site/ as it is
#
# The version is Bin.version (BinKit/Sources/BinRip/DriveConstants.swift), which the logs and tags carry; the
# project's MARKETING_VERSION must match it. The build number is the time (YYYYMMDDHHMM), as Cue's is: above the
# development builds' 1, and rising from one release to the next, as Sparkle needs.
#
# Environment: NOTARY_PROFILE (default blit-notary), OUT (default build/release)

set -euo pipefail
cd "$(dirname "$0")/.."

TEAM=F87BNUZAVJ
PROFILE=${NOTARY_PROFILE:-blit-notary}
OUT=${OUT:-build/release}
DERIVED=build/DerivedData-archive
TARGET=/Applications/Bin.app
SITE=https://bin.floor1point2.com
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}

deploy() {
  echo "==> Deploying site/ to $SITE"
  npx --yes wrangler@latest deploy
}

if [[ "${SITE_ONLY:-0}" == 1 ]]; then deploy; exit 0; fi

VERSION=$(sed -nE 's/.*static let version = "([^"]+)".*/\1/p' BinKit/Sources/BinRip/DriveConstants.swift)
PROJECT_VERSION=$(sed -nE 's/.*MARKETING_VERSION = ([^;]+);.*/\1/p' Bin.xcodeproj/project.pbxproj | sort -u)
[[ -n $VERSION && $PROJECT_VERSION == "$VERSION" ]] \
  || { echo "MARKETING_VERSION ($PROJECT_VERSION) isn't Bin.version ($VERSION): set them the same." >&2; exit 1; }

# Asked first, before the build's minutes. Only ever replaces Bin, and never while it runs: quitting it could
# stop a rip.
if [[ "${INSTALL:-0}" == 1 ]]; then
  if [[ -e $TARGET ]] && [[ $(defaults read "$TARGET/Contents/Info" CFBundleIdentifier 2>/dev/null) != floor1point2.Bin ]]; then
    echo "$TARGET is another app, not Bin: move it aside first." >&2
    exit 1
  fi
  if pgrep -qf "$TARGET/Contents/MacOS/Bin"; then
    echo "Bin is running from $TARGET: quit it first (⌘Q), then run this again." >&2
    exit 1
  fi
fi
# What's published is what's committed.
if [[ "${PUBLISH:-0}" == 1 ]]; then
  [[ "${SKIP_NOTARIZE:-0}" == 1 ]] && { echo "PUBLISH needs a notarized build: leave SKIP_NOTARIZE out." >&2; exit 1; }
  if [[ -n $(git status --porcelain -- Bin BinKit Support Bin.xcodeproj site) ]]; then
    echo "Uncommitted changes in the app or the site: commit them first, so the release is what's in git." >&2
    git status --short -- Bin BinKit Support Bin.xcodeproj site >&2
    exit 1
  fi
fi

rm -rf "$OUT"
mkdir -p "$OUT"
BUILD=$(date +%Y%m%d%H%M)

echo "==> Resolving packages"
xcodebuild -resolvePackageDependencies -project Bin.xcodeproj -scheme Bin -derivedDataPath "$DERIVED" -quiet
SPARKLE_BIN="$DERIVED/SourcePackages/artifacts/sparkle/Sparkle/bin"
# The third-party notices follow the Sparkle that's built in.
scripts/acknowledgements.py "$DERIVED/SourcePackages/checkouts"
if [[ "${PUBLISH:-0}" == 1 ]] && [[ -n $(git status --porcelain -- Bin/Resources/Credits.rtf) ]]; then
  echo "Sparkle's notices changed (Bin/Resources/Credits.rtf): commit it, then run this again." >&2
  exit 1
fi

if [[ "${PUBLISH:-0}" == 1 ]]; then
  # The key that signs must be the one installed copies trust.
  [[ -x "$SPARKLE_BIN/generate_keys" ]] || { echo "Sparkle's tools not found under $DERIVED" >&2; exit 1; }
  KEY=$("$SPARKLE_BIN/generate_keys" -p 2>/dev/null) \
    || { echo "No Sparkle key in this Mac's Keychain (see the top of this script)." >&2; exit 1; }
  [[ $KEY == $(/usr/libexec/PlistBuddy -c "Print :SUPublicEDKey" Support/Info.plist) ]] \
    || { echo "The Keychain's Sparkle key isn't the one in Support/Info.plist: stopping." >&2; exit 1; }
fi

echo "==> Archiving Bin $VERSION (Release, build $BUILD)"
xcodebuild -project Bin.xcodeproj -scheme Bin -configuration Release \
  -archivePath "$OUT/Bin.xcarchive" -derivedDataPath "$DERIVED" -destination 'generic/platform=macOS' \
  -allowProvisioningUpdates CURRENT_PROJECT_VERSION="$BUILD" -quiet archive
ARCHIVED="$OUT/Bin.xcarchive/Products/Applications/Bin.app"
# The sources as they are, as scripts/build-bin.sh checks for development builds.
stale=$(find Bin BinKit/Sources -name '*.swift' -newer "$ARCHIVED/Contents/MacOS/Bin" | head -1)
if [[ -n $stale ]]; then
  echo "The archive is older than $stale: stopping." >&2
  exit 1
fi

cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>developer-id</string>
  <key>teamID</key><string>$TEAM</string>
  <key>signingStyle</key><string>automatic</string>
</dict>
</plist>
PLIST

echo "==> Exporting with Developer ID"
xcodebuild -exportArchive -archivePath "$OUT/Bin.xcarchive" -exportOptionsPlist "$OUT/ExportOptions.plist" \
  -exportPath "$OUT" -allowProvisioningUpdates -quiet

APP="$OUT/Bin.app"
codesign --verify --deep --strict "$APP"
SIGNED=$(codesign -dvv "$APP" 2>&1)   # -vv: the authorities (-v shows none)
grep -E "^Authority=Developer ID|^TeamIdentifier|runtime" <<<"$SIGNED" || true
grep -q "^Authority=Developer ID Application" <<<"$SIGNED" || { echo "Not signed with Developer ID: stopping." >&2; exit 1; }
# Everything it loads is the system's or inside the app: anything else (a Homebrew dylib) fails to load under the
# hardened runtime, and isn't on other Macs (0.0.1, 2026-12-12).
outside=$(otool -L "$APP/Contents/MacOS/Bin" | tail -n +2 | awk '{print $1}' | grep -vE '^(/System/|/usr/lib/|@rpath/)' || true)
[[ -z $outside ]] || { echo "Bin links libraries outside the app and the system: $outside" >&2; exit 1; }
[[ $(/usr/libexec/PlistBuddy -c "Print :SUFeedURL" "$APP/Contents/Info.plist") == "$SITE/appcast.xml" ]] \
  || { echo "The app's SUFeedURL isn't $SITE/appcast.xml: stopping." >&2; exit 1; }

if [[ "${SKIP_NOTARIZE:-0}" != 1 ]]; then
  echo "==> Notarizing (this usually takes a few minutes)"
  ditto -c -k --keepParent "$APP" "$OUT/Bin-notarize.zip"
  xcrun notarytool submit "$OUT/Bin-notarize.zip" --keychain-profile "$PROFILE" --wait
  xcrun stapler staple "$APP"
  rm -f "$OUT/Bin-notarize.zip"
  spctl --assess --type execute -vv "$APP"
fi

ZIP="$OUT/Bin-$VERSION-$BUILD.zip"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "==> $ZIP ($(du -h "$ZIP" | cut -f1))"

if [[ "${PUBLISH:-0}" == 1 ]]; then
  echo "==> Publishing $VERSION ($BUILD) as an update"
  # Cloudflare serves static assets up to 25 MiB.
  (( $(stat -f %z "$ZIP") < 25 * 1024 * 1024 )) || { echo "$ZIP is over Cloudflare's 25 MiB for an asset: stopping." >&2; exit 1; }
  # The EdDSA signature and length, signed with the key in this Mac's Keychain.
  SIGNATURE=$("$SPARKLE_BIN/sign_update" "$ZIP")
  MIN_OS=$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" "$APP/Contents/Info.plist" 2>/dev/null || echo "27.0")
  NAME="Bin-$VERSION-$BUILD.zip"   # a name of its own: one served from a cache under an old name wouldn't match its signature
  mkdir -p site/downloads
  # What the site serves now is kept until the new one is deployed: if the deploy fails, site/ goes back to
  # it, so the folder and the next deploy never hold an appcast for an update that was not published.
  BEFORE="$OUT/site-before"
  rm -rf "$BEFORE"; mkdir -p "$BEFORE/downloads"
  cp -p site/downloads/Bin*.zip "$BEFORE/downloads/" 2>/dev/null || true
  cp -p site/appcast.xml "$BEFORE/" 2>/dev/null || true
  restore_site() {
    echo "The deploy failed: putting site/ back as it was. Nothing was published or committed." >&2
    rm -f site/downloads/Bin*.zip
    cp -p "$BEFORE"/downloads/Bin*.zip site/downloads/ 2>/dev/null || true
    if [[ -e "$BEFORE/appcast.xml" ]]; then cp -p "$BEFORE/appcast.xml" site/appcast.xml; else rm -f site/appcast.xml; fi
  }
  rm -f site/downloads/Bin*.zip             # the site keeps the current release only
  cp "$ZIP" "site/downloads/$NAME"          # Sparkle's
  cp "$ZIP" site/downloads/Bin.zip          # the page's Download button (the same bytes: one blob in git)
  NOTES_HTML=$(printf '%s' "${NOTES:-Fixes and improvements.}" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g')
  cat > site/appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Bin</title>
    <link>$SITE/appcast.xml</link>
    <description>Updates for Bin</description>
    <language>en</language>
    <item>
      <title>Bin $VERSION</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$MIN_OS</sparkle:minimumSystemVersion>
      <description><![CDATA[<p>$NOTES_HTML</p>]]></description>
      <enclosure url="$SITE/downloads/$NAME" type="application/octet-stream" $SIGNATURE />
    </item>
  </channel>
</rss>
XML
  deploy || { restore_site; exit 1; }
  git add site/downloads site/appcast.xml
  git commit -q -m "Publish Bin $VERSION ($BUILD)" -- site/downloads site/appcast.xml
  echo "==> Published: $SITE/downloads/$NAME"
fi

if [[ "${INSTALL:-0}" == 1 ]]; then
  echo "==> Installing $TARGET"
  # Asked again here: the check at the top was many minutes ago (a build and a notarization), and Bin may
  # have been opened, and a rip started, since.
  if pgrep -qf "$TARGET/Contents/MacOS/Bin"; then
    echo "Bin is running from $TARGET: it was not replaced. Quit it (⌘Q), then: ditto \"$APP\" \"$TARGET\"" >&2
    exit 1
  fi
  rm -rf "$TARGET.new"
  ditto "$APP" "$TARGET.new"
  rm -rf "$TARGET"
  mv "$TARGET.new" "$TARGET"
  "$LSREGISTER" -f "$TARGET"
  echo "Installed $TARGET: Bin $VERSION ($BUILD), from $(git rev-parse --short HEAD). Open it from /Applications."
fi

# Only the installed copy should be the one macOS opens: not the export's or the archive's.
for copy in "$APP" "$ARCHIVED" "$DERIVED"/Build/Intermediates.noindex/ArchiveIntermediates/Bin/InstallationBuildProductsLocation/Applications/Bin.app; do
  if [[ -d "$copy" ]]; then "$LSREGISTER" -u "$PWD/$copy" >/dev/null 2>&1 || "$LSREGISTER" -u "$copy" >/dev/null 2>&1 || true; fi
done
