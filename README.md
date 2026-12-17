# Bin

**A native macOS CD ripper that does one thing: secure, verified, maximum-quality FLAC from one specific drive.**

Insert a disc, and Bin produces a bit-exact FLAC rip with tags, cover art, a cue sheet and a log. There are no formats to choose and no ripping preferences to set.

- **One output.** FLAC at maximum compression, one file per track, plus a cue sheet and a rip log.
- **One drive.** Bin is calibrated for a single Apple USB SuperDrive (firmware 2.03, an HL-DT-ST GX50N inside). Read offset, cache handling and read speed are measured once and built in. Bin refuses to rip on any other drive rather than rip with the wrong settings.
- **Verified.** Every rip is a secure rip with re-reads on error, checked against AccurateRip. A disc AccurateRip doesn't know is read twice. Each track ends as ACCURATE, CONSISTENT or SUSPECT, and the three are never shown as the same checkmark.

![Bin's window after an accurate rip: the album's cover and details, and twelve tracks each marked Accurate](site/window.jpg)

The name comes from BIN/CUE, the classic disc-image pair. Bin is the companion to Cue, a player, and one of a family of small Mac apps with Blit and Rune.

**[bin.floor1point2.com](https://bin.floor1point2.com/)** has the download: a signed, notarized build that updates itself.

## Status

Bin 0.0.3 (2026-12-16). It is a personal tool, published as it is. The app, the `bin` command-line tool and the engine are built, and its rips of the test discs are bit-identical to stock XLD's. The release acceptance tests in the PRD (ten discs against XLD, a damaged disc, a second drive, offline rips) are mostly not run yet, so XLD is still the reference.

If you don't have this exact drive, Bin will tell you so and stop. To use it with another drive you would measure that drive and change the constants in [DriveConstants.swift](BinKit/Sources/BinRip/DriveConstants.swift); a wrong read offset gives rips that look fine and aren't.

**[PRD.md](PRD.md)** is the living product document: scope, the drive, ripping requirements, file and folder organization, design, validation, release gates and open questions, with measurements and decisions written back in as they happened.

## How it's built

Bin does not reimplement secure ripping. It reuses the ripping core of [X Lossless Decoder (XLD)](https://tmkk.undo.jp/xld/index_e.html) by tmkk, source revision r663: the drive backend, cdparanoia, the secure ripper engine, AccurateRip verification, the FLAC output and the rip log. That code carries years of fixes for real drives and real discs. It was vendored untouched in one commit, and every change to it since is its own commit that says why.

Everything around the core is new, in Swift: the sequence that turns "a disc is in the drive" into "an album folder exists", MusicBrainz and Cover Art Archive lookup, naming, tags, and one window.

| Path | Holds |
|---|---|
| `Bin/` | The app: SwiftUI views, the model, the theme |
| `BinKit/` | The engine, a Swift package: `XLDCore` and `XLDFlacOutput` (vendored C and Objective-C), `BinRip`, `BinMetadata`, `BinNaming`, `BinFLAC`, the `bin` tool, and the tests |
| `design/` | The approved mockups and prototypes |
| `scripts/` | Build, check and release scripts, and the brand images' page |
| `site/` | The app's web page and Sparkle update feed |

## Building

Requirements: macOS 27 on Apple silicon, Xcode 27, and Homebrew's `flac` and `libogg`, whose static libraries are linked in from `/opt/homebrew`.

```bash
brew install flac libogg
```

Run the tests and build the app (Debug, signed to run locally):

```bash
scripts/check.sh
```

Build and run the command-line tool:

```bash
cd BinKit && swift run bin drive
```

`scripts/release.sh` signs, notarizes and publishes with the author's Developer ID and Sparkle key. A fork needs its own team, bundle identifier, update feed and `SUPublicEDKey` in [Support/Info.plist](Support/Info.plist).

Not planned: other output formats, other drives, a player, burning, or batch conversion of files.

## Credits and licensing

Bin's own code is © 2026 Bill Anastas, free software under the GNU General Public License, version 2 or (at your option) any later version; see [LICENSE](LICENSE). It comes with no warranty.

Bin is built on other people's work, and each part keeps its own terms. [THIRD_PARTY.md](THIRD_PARTY.md) lists every part, where it came from and its license.

- [XLD](https://tmkk.undo.jp/xld/index_e.html) by tmkk, for the ripping core.
- [cdparanoia](https://xiph.org/paranoia/) by Monty and Xiph.Org.
- [FLAC](https://xiph.org/flac/) by Xiph.Org.
- [Sparkle](https://sparkle-project.org) for updates.
- [MusicBrainz](https://musicbrainz.org) and the [Cover Art Archive](https://coverartarchive.org) for metadata and covers.
- [AccurateRip](http://www.accuraterip.com/) for verification. Access by third-party programs is regulated; see [their terms](http://www.accuraterip.com/3rdparty-access.htm).
- Silkscreen and VT323, under the SIL Open Font License.
