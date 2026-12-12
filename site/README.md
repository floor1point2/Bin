# site/

Bin's website, served at **bin.floor1point2.com**: one page about Bin, marked closed alpha with no download, the update feed installed copies check (`appcast.xml`), and the current release (`downloads/`). Static, no build step, nothing loaded from other servers. It follows Cue's page (`../Cue/site/`).

- **Unlisted.** Bin is a personal tool and the licensing of the reused code hasn't been reviewed for distribution (PRD › Non-goals, The ripping core): nothing links here, it isn't in floor1point2.com's `apps.json`, every response says `noindex` (`_headers` and a meta tag) and `robots.txt` turns crawlers away.
- **Design:** Bin's palette and type (`Bin/Theme/Theme.swift`): the family's greys, banast.as yellow `#FCCD03` for what's live or proven, Silkscreen for labels and VT323 for numbers. `window.jpg` is the approved mockup `design/mockups/4-done-accurate.png`.
- **Copy:** literal and short. Every number comes from the PRD (the drive, the offset, the V2 comparison with stock XLD).
- **No download (closed alpha, 2026-12-12):** as Whiterose's and Repertory's pages, the button is a greyed-out "Closed alpha" with a note that there's no download. The page reads `appcast.xml` only for the version and date. Copies already installed update through Sparkle.
- **Fonts:** Silkscreen and VT323, SIL Open Font License, texts in `fonts/`.

Preview locally:

```bash
python3 -m http.server 8765 --directory site
```

## Hosting

Cloudflare, as the Worker `bin` serving this folder as static assets (`wrangler.jsonc` at the repository's root; Cloudflare's current form of Pages), deployed from this Mac with wrangler, not from git: `SITE_ONLY=1 scripts/release.sh` deploys `site/` as it is. `bin.floor1point2.com` is its custom domain, set in `wrangler.jsonc`. `_headers` applies as on Pages; `.assetsignore` keeps this README off the site. A missing path gets `404.html` with a 404 (`not_found_handling`).

## Downloads and updates

`PUBLISH=1 NOTES="…" scripts/release.sh` builds, notarizes and staples Bin, then puts the zip here as `downloads/Bin-<version>-<build>.zip`, the one Sparkle fetches (there's no stable `Bin.zip`: nothing links to a download), writes `appcast.xml`, deploys, and commits those. Each zip is signed with the family's EdDSA key (Blit's, as Cue's and Rune's are), from the release Mac's Keychain; the public half is `SUPublicEDKey` in `Support/Info.plist`. Only the current release is kept.
