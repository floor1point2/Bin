# Bin

**A native macOS CD ripper that does one thing: secure, verified, maximum-quality FLAC from one specific drive.**

Insert a disc, and Bin produces a bit-exact FLAC rip with tags, cover art, a cue sheet and a log. There are no formats to choose and no ripping preferences to set.

- **One output.** FLAC at maximum compression, one file per track, plus a cue sheet and a rip log.
- **One drive.** Bin is calibrated for a single Apple USB SuperDrive (firmware 2.03). Read offset, cache handling and read speed are measured once and built in. Bin refuses to rip on any other drive rather than rip with the wrong settings.
- **Verified.** Every rip is a secure rip with re-reads on error, checked against AccurateRip.

The name comes from BIN/CUE, the classic disc-image pair. Bin is the companion to [Cue](https://github.com/floor1point2/Cue), which plays what Bin rips, and is part of a family with [Blit](https://github.com/banastas/Blit) and [Rune](https://github.com/banastas/Rune).

**[PRD.md](PRD.md)** is the living product document: scope, the drive, ripping requirements, file and folder organization, design, validation spikes, release gates, and open questions.

**Status:** PRD draft 1, 2026-12-11. No code yet. The first step is a proof of concept with no interface: build the ripping core on Apple silicon and rip one disc to FLAC from the command line.

## How it's built

Bin does not reimplement secure ripping. It reuses the ripping core of [X Lossless Decoder (XLD)](https://tmkk.undo.jp/xld/index_e.html) by tmkk: the drive backend, cdparanoia, the secure ripper engine, AccurateRip verification and the rip log. That code carries years of fixes for real drives and real discs, and it stays as it is.

Everything around the core is new: a small Swift app that runs the rip sequence and shows it, with libFLAC for encoding.

## Roadmap

1. **Proof of concept.** Build the XLD core for arm64 and rip one disc to FLAC from the command line. The output has to match stock XLD bit for bit.
2. **Calibration.** Measure this drive: read offset (confirmed against AccurateRip), cache size, whether its C2 error reporting can be trusted, and the best read speed.
3. **The app.** Disc detection, metadata and cover art lookup, the rip, verification, and the log, in one window.

Not planned: other output formats, other drives, a player, burning, or batch conversion of files.

## Platform

macOS 27 and later, Apple silicon only. Swift and SwiftUI for the app; C and Objective-C for the ripping core.

## Credits and licensing

- [XLD](https://tmkk.undo.jp/xld/index_e.html) by tmkk, for the ripping core.
- [cdparanoia](https://xiph.org/paranoia/) by Monty, LGPL 2.1.
- [FLAC](https://xiph.org/flac/) by Xiph.Org.
- [AccurateRip](http://www.accuraterip.com/). Third-party access is regulated; see their terms.

Bin is a personal tool and this repository is private. Licensing of the reused code needs a proper review before anything is distributed.
