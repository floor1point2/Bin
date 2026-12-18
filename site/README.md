# site/

Bin's website, served at **bin.floor1point2.com**: one page about Bin with its download, the update feed installed copies check (`appcast.xml`), and the current release (`downloads/`). Static, no build step. One thing comes from another server: the Floor 1.2 bar at the top of the page, a script and its font from floor1point2.com (`_headers` allows exactly those; if it can't load, the page is as it was without it). It follows Cue's page (`../Cue/site/`).

- **Listed, with a download (2026-12-17).** Until then the site was unlisted and marked closed alpha, waiting on the licensing review (PRD › The ripping core). Now the Download button links to `downloads/Bin.zip` in the HTML itself, so it works without JavaScript; `robots.txt` lets crawlers in and names `sitemap.xml`; the page has a canonical address and a link preview. The page links to the source on GitHub, which a GPL program's download has to offer. `404.html` stays `noindex`. Listed in floor1point2.com's `apps.json` (its Open source section and the bar).
- **Design:** Bin's palette and type (`Bin/Theme/Theme.swift`): the family's greys, banast.as yellow `#FCCD03` for what's live or proven, Silkscreen for labels and VT323 for numbers. `window.jpg` is the app itself: a Debug build of 0.0.3 in its fixed "done, accurate" state (`Bin -BinState done-accurate -BinCover cover.jpg -BinClean YES -BinSnapshot window.png`, then to JPEG; the README shows the same file), which replaced the approved mockup on 2026-12-17.
- **Copy:** literal and short. Every number comes from the PRD (the drive, the offset, the V2 comparison with stock XLD).
- **Brand images:** `brand/bin-card-1200x630.png` (the link preview, `og:image`) and `brand/bin-github-1280x640.png` (the repository's social preview, uploaded by hand in GitHub › Settings › General) are drawn by `scripts/brand/bin-brand.html` and rendered by `scripts/make-brand.sh`, as Blit's and Rune's are. To change one, edit the page, run the script and commit the PNGs.
- **Icon:** `icon.svg` and `favicon.svg` are written by `scripts/make-icon.swift … --site site`, with the app's icon. Run `scripts/make-brand.sh` after it: the share images draw `icon.svg`.
- **Fonts:** Silkscreen and VT323, SIL Open Font License, texts in `fonts/`.

Preview locally:

```bash
python3 -m http.server 8765 --directory site
```

## Hosting

Cloudflare, as the Worker `bin` serving this folder as static assets (`wrangler.jsonc` at the repository's root; Cloudflare's current form of Pages), deployed from this Mac with wrangler, not from git: `SITE_ONLY=1 scripts/release.sh` deploys `site/` as it is. `bin.floor1point2.com` is its custom domain, set in `wrangler.jsonc`. `_headers` applies as on Pages; `.assetsignore` keeps this README off the site. A missing path gets `404.html` with a 404 (`not_found_handling`).

## Downloads and updates

`PUBLISH=1 NOTES="…" scripts/release.sh` builds, notarizes and staples Bin, then puts the zip here twice, `downloads/Bin-<version>-<build>.zip` (the one Sparkle fetches) and `downloads/Bin.zip` (the Download button; the same bytes, so one object in git), writes `appcast.xml`, deploys, and commits those. Each zip is signed with the family's EdDSA key (Blit's, as Cue's and Rune's are), from the release Mac's Keychain; the public half is `SUPublicEDKey` in `Support/Info.plist`. Only the current release is kept.
