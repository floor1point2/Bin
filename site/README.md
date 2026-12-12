# site/

Bin's website, served at **bin.floor1point2.com**: one page about Bin with a Download button, the update feed installed copies check (`appcast.xml`), and the current release (`downloads/`). Static, no build step, nothing loaded from other servers. It follows Cue's page (`../Cue/site/`).

- **Unlisted.** Bin is a personal tool and the licensing of the reused code hasn't been reviewed for distribution (PRD › Non-goals, The ripping core): nothing links here, it isn't in floor1point2.com's `apps.json`, every response says `noindex` (`_headers` and a meta tag) and `robots.txt` turns crawlers away.
- **Design:** Bin's palette and type (`Bin/Theme/Theme.swift`): the family's greys, banast.as yellow `#FCCD03` for what's live or proven, Silkscreen for labels and VT323 for numbers. `window.jpg` is the approved mockup `design/mockups/4-done-accurate.png`.
- **Copy:** literal and short. Every number comes from the PRD (the drive, the offset, the V2 comparison with stock XLD).
- **Download:** the page reads `appcast.xml` for the version, date and size and turns the Download button on; before the first release it says "No release yet".
- **Fonts:** Silkscreen and VT323, SIL Open Font License, texts in `fonts/`.

Preview locally:

```bash
python3 -m http.server 8765 --directory site
```

## Hosting

Cloudflare Pages, project `bin`, deployed by direct upload from this folder (the repository is private, so Pages isn't connected to it): `SITE_ONLY=1 scripts/release.sh` deploys `site/` as it is. `bin.floor1point2.com` is the project's custom domain. `404.html` matters: without it Pages answers a missing path with `index.html` and a 200.

## Downloads and updates

`PUBLISH=1 NOTES="…" scripts/release.sh` builds, notarizes and staples Bin, then puts the zip here as `downloads/Bin-<version>-<build>.zip` (the one Sparkle fetches) and `downloads/Bin.zip` (the Download button), writes `appcast.xml`, deploys, and commits those. Each zip is signed with the family's EdDSA key (Blit's, as Cue's and Rune's are), from the release Mac's Keychain; the public half is `SUPublicEDKey` in `Support/Info.plist`. Only the current release is kept.
