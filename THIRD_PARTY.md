# Third-party code and data

Bin is built on other people's work. Each part below keeps its own copyright and terms; nothing here relicenses it. Reviewed 2026-12-17.

Everything not listed here is Bin's own code, under the GNU General Public License, version 2 or later ([LICENSE](LICENSE)).

## Vendored source

| Part | Where | From | Terms |
|---|---|---|---|
| XLD ripping core | `BinKit/Sources/XLDCore/XLD*`, `XLD_Prefix.pch` | [X Lossless Decoder](https://tmkk.undo.jp/xld/index_e.html) r663 (20250302), © tmkk (Taihei Momma) | See [XLD](#xld) below |
| XLD FLAC output | `BinKit/Sources/XLDFlacOutput/` | The same, `XLDFlacOutput/` | As above |
| cdparanoia III 10.2 | `BinKit/Sources/XLDCore/paranoia/` except `cachetest.c` | [Xiph.Org](https://xiph.org/paranoia/), © Monty, as changed by XLD | LGPL 2.1 |
| cdparanoia cache test | `BinKit/Sources/XLDCore/paranoia/cachetest.c` | cdparanoia, © 2008 Monty | GPL 2 or later |
| libebur128 | `BinKit/Sources/XLDCore/ebur128.c`, `.h` | © 2011 Jan Kokemüller | MIT |
| ReplayGain analysis | `BinKit/Sources/XLDCore/gain_analysis.c`, `.h` | © 2001 David Robinson and Glen Sawyer | LGPL 2.1 or later |

The files were committed byte for byte as they are upstream (commit `1a6854b`), and each later change to them is its own commit, so `git diff 1a6854b -- BinKit/Sources/XLDCore BinKit/Sources/XLDFlacOutput` shows every difference from XLD. Bin's own bridge, `BinKit/Sources/XLDCore/Bin/BinXLD.m` and `include/BinXLD.h`, is not XLD's.

`cachetest.c` is `#import`ed by `XLDCDDARipper.m`, as in XLD, so it is compiled into every build. A built copy of Bin therefore contains GPL code, and distributing one means meeting the GPL for the whole program.

### XLD

XLD's source is public at [sourceforge.net/p/xld/code](https://sourceforge.net/p/xld/code/), but the tree holds no license file and the file headers say only "Copyright tmkk. All rights reserved." What states a license is outside the source:

- The SourceForge project page lists **Open Software License 3.0**.
- The Hydrogenaudio wiki says the source "is released under the GPL", and MacPorts' port lists **GPL-2**.

These disagree, and OSL 3.0 and the GPL are not compatible with each other. Bin treats XLD's files as tmkk's, published by him as open source, under whichever of those he intends. **Not settled:** which one. The author has not been asked.

## Linked libraries

| Part | How | Terms |
|---|---|---|
| [libFLAC](https://xiph.org/flac/) 1.5.0 | Homebrew's static library, linked in | BSD 3-clause (Xiph.Org) |
| [libogg](https://xiph.org/ogg/) | Homebrew's static library, linked in | BSD 3-clause (Xiph.Org) |
| [Sparkle](https://sparkle-project.org) 2.10 | Swift package | MIT, with the notices in `Bin/Resources/Credits.rtf`, shown in About Bin |

## Fonts

Silkscreen and VT323, in `Bin/Resources/Fonts/` and `site/fonts/`, under the SIL Open Font License 1.1. Each license text is beside its font.

## Services

Bin's source contains no data from these; a running copy asks them.

- **[AccurateRip](http://www.accuraterip.com/)**, © Illustrate. Its [terms](http://www.accuraterip.com/3rdparty-access.htm) say access by third-party programs, open-source access routines included, "requires prior agreement", and commercial use needs a license. Bin reaches it through XLD's own code and sends XLD's User-Agent. No agreement has been asked for in Bin's name, and the site has offered the app for download since 2026-12-17 (the user's call). **Not settled.**
- **[MusicBrainz](https://musicbrainz.org)** and the **[Cover Art Archive](https://coverartarchive.org)**, for metadata and covers. The two fixtures in `BinKit/Tests/BinMetadataTests/Fixtures/` are MusicBrainz responses, whose core data is CC0.
