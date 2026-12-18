# Bin

**A native macOS CD ripper that does one thing: secure, verified FLAC from one specific drive.**

Bin's first release should replace XLD for ripping the user's CDs. A disc goes in, and an album folder comes out that can be moved into the music library as it is: named and organized the way the library already is, tagged, with a cover, a cue sheet and a log that says how far the rip was proven. It is the fourth app in a family with [Blit](https://github.com/banastas/Blit), [Rune](https://github.com/banastas/Rune) and [Cue](https://github.com/floor1point2/Cue), and the companion to Cue, which plays what Bin rips.

> **Status:** Draft 6, 2026-12-12. Bin 0.0.1 is released: Developer ID signed, notarized, installed in /Applications, and published with Sparkle updates on an unlisted site, bin.floor1point2.com (see [Releases](#releases)). Not yet ripped with that build. Draft 5, 2026-12-11: the app (delivery stage 6) is built and verified on the drive with both test discs: its rip of the first is bit-identical to stock XLD, and cancel and re-rip work from the window (see Delivery sequence). Next is acceptance (stage 7, G1-G10). Earlier the same day: stages 3 and 4 built in `bin` and BinKit and verified on the first test disc, and the mockups approved (stage 5). Earlier: proof of concept done and the drive constants set (DR2). V1 and V2 were run on 2026-12-11. XLD's core builds as `BinKit`, and `bin rip` ripped the first test disc with every track matching AccurateRip; and the same disc ripped in stock XLD the same day gave identical audio on all 12 tracks, so V2 is done. The name is Bin (decided 2026-12-11): from BIN/CUE, the classic disc-image pair, so Bin and Cue are a matched set. Redbook was the runner-up. This document defines product requirements and proposed acceptance tests, not an implemented or validated ripper. Following Blit, Rune and Cue, it is the living PRD: measurements and decisions get written back into it, with dates, as they happen. Anything marked *proposed* is a draft position that the user has not yet confirmed.

---

## Contents

1. [Why](#why)
2. [Scope](#scope)
3. [Target platform](#target-platform)
4. [The drive](#the-drive)
5. [The ripping core](#the-ripping-core)
6. [Ripping requirements](#ripping-requirements)
7. [Files and folders](#files-and-folders)
8. [Metadata and artwork](#metadata-and-artwork)
9. [Product experience](#product-experience)
10. [Privacy](#privacy)
11. [Technical validation before committing to architecture](#technical-validation-before-committing-to-architecture)
12. [Release acceptance](#release-acceptance)
13. [Delivery sequence](#delivery-sequence)
14. [Releases](#releases)
15. [Open questions](#open-questions)

---

## Why

XLD works, and its rips are trusted. But it is a general tool: every format, every drive, a preferences window full of settings that have to be right, and an interface that shows its age. The user rips CDs for one purpose, the best possible FLAC files for the library Cue plays, on one drive.

That sets the bar. Bin doesn't need XLD's range. It needs to produce rips that are at least as trustworthy as XLD's, with nothing to configure and nothing to tidy up afterwards. Until release acceptance passes, XLD stays installed as the fallback and as the reference Bin is measured against.

## Scope

### Confirmed

- **Input:** audio CDs (CD-DA) in the user's Apple USB SuperDrive.
- **Output:** FLAC, one file per track, 16-bit, 44.1 kHz, stereo, exactly as the disc holds it.
- **One drive.** Bin is calibrated for one drive model and firmware and refuses to rip on anything else ([The drive](#the-drive)).
- **Secure ripping reused, not rewritten.** The ripping logic is XLD's ([The ripping core](#the-ripping-core)).
- **The rip location is a setting** (the user, 2026-12-11). Bin never writes into the music library unless the user points it there. The user will not rip directly to the library share.
- **Folder and file organization follows the existing library** (the user, 2026-12-11; [Files and folders](#files-and-folders)).
- **Design language follows Cue** (the user, 2026-12-11; [Product experience](#product-experience)).

### Not in the first release

- Other output formats (ALAC, WAV, MP3, AAC, Opus), and any conversion of existing files.
- Other drives, and drive setup of any kind.
- Burning, disc images (a single BIN or FLAC image with a cue sheet), DVD-Audio, SACD.
- A player. Cue plays.
- Moving the finished rip into the library. Blit does that, with its own verification.
- Rewriting XLD's ripping logic in another language (considered 2026-12-11 and dropped: the risk is all in the part being kept).
- Batch queues across several drives, and robot loaders.
- Sale or public distribution. Bin is a personal tool; see [The ripping core](#the-ripping-core) on licensing. Its site is unlisted for that reason ([Releases](#releases)).

## Target platform

As Cue (Rune PRD §0, T1-T10), except where noted:

- macOS 27 and later, Apple silicon only. Swift 6, SwiftUI with AppKit where needed, Xcode 27. No compatibility code.
- **Engine package, app, CLI (T2).** `BinKit`, a local Swift package: the vendored ripping core as a C and Objective-C target, the rip sequence, metadata, and file naming as Swift libraries with unit tests, and a `bin` command-line tool. The app links it. The CLI exists first and is how the proof of concept is run.
- **Not sandboxed.** Bin needs raw access to the optical drive and writes to a folder of the user's choosing.
- **Distribution:** Developer ID signed and notarized, with Sparkle updates from an unlisted site, as Cue's (the user, 2026-12-12; see [Releases](#releases)).
- **Dependencies (T7):** XLD's ripping core and cdparanoia (vendored source), libFLAC (built from source into the app, not taken from Homebrew), and Sparkle for updates (Swift package, 2.10). *As of 2026-12-12:* libFLAC 1.5.0 and libogg are Homebrew's static libraries, linked into the binary; building them from source is still to do. Nothing else is planned.
- **Persistence (T8):** preferences in `UserDefaults`; a rip history as JSON Lines in `~/Library/Application Support/Bin/`.

## The drive

Read from the Mac on 2026-12-11:

| | |
|---|---|
| Identifies as | Apple SuperDrive |
| Firmware | 2.03 |
| Connection | USB |
| Cache | 768 KB |
| macOS support level | Unsupported (generic drive support) |

Read through XLD's drive backend (`bin drive`) on 2026-12-11, the mechanism inside reports itself as **HL-DT-ST `DVDRW  GX50N`, firmware RR06**. "Apple SuperDrive 2.03" is what macOS shows for the enclosure. Bin's log names the mechanism; stock XLD's log of the same disc (2026-12-11) names the enclosure, "Apple SuperDrive (revision 2.03)", so the two read the name by different routes and Bin's log should be brought into line with XLD's or state both. DR1 has to decide which pair of names it locks on. *Explained 2026-12-11:* in r663, `read_hw_info` in `XLDCDDABackend.c` reads the name macOS gives the drive and, when that is "Apple" / "SuperDrive", replaces it with the SCSI INQUIRY data of the mechanism inside. The released XLD 20250302 doesn't, so it logs the enclosure; the r663 source is newer than that release on this point. Both names are stable and both are this drive. Bin now locks on both (DR1), and its log gives the enclosure on the `Used drive` line as stock XLD does, with the mechanism on a `Mechanism` line below it. XLD's cache measurement on the same day found a cache of 18 sectors (41 KB), not the 768 KB above, and found that seeking backwards does not flush it. XLD's verdict: "small enough for cdparanoia III 10.2 engine, but backseeking doesn't seem to work for flushing cache. Please be careful with this drive." It took 287 seconds.

- **DR1 · Drive lock.** At launch and whenever a disc appears, Bin reads the drive's vendor, product and firmware strings. If they are not the calibrated drive, Bin shows what it found and does not rip. No override in the interface: a wrong read offset produces rips that look fine and are not. *Built 2026-12-11 (`bin`, stage 3):* both pairs must match, the enclosure as macOS reads it (Apple / SuperDrive / 2.03) and the mechanism as XLD's backend reads it (HL-DT-ST / `DVDRW  GX50N` / RR06), ignoring case and runs of spaces. Checked on every `bin rip`, `bin rerip` and `bin lookup` before anything is read; `bin drive` shows the result. Tested by unit tests only for a refusal: no other drive was attached (G8).
- **DR2 · Calibration is built in.** Read offset, cache handling, use of C2 error pointers, read speed and retry count are constants in one place in the source (`BinKit/Sources/BinRip/DriveConstants.swift`), each with the date and measurement that set it. There are no ripping preferences. *Set 2026-12-11 (the user's call: no separate calibration run):* read offset +6, cdparanoia mode, C2 pointers off, XLD's default read speed, 20 retries. These are the settings of the first test rip, which matched AccurateRip on every track and matched stock XLD bit for bit (V2).
- **DR3 · Read offset.** To be measured, not assumed. The drive reports itself only as "Apple SuperDrive", and XLD's bundled offset list has no entry under that name. The mechanisms Apple commonly used in this enclosure (the GX30N, GX40N and GX50N) are all listed at +6, which is the expected answer. It is confirmed by ripping discs that are in AccurateRip and finding the offset at which they match (validation V3). *2026-12-11:* XLD's offset list does have the mechanism's own name, `DVDRW  GX50N`, at +6, so stock XLD's automatic offset would pick +6 for this drive. The first test disc, ripped at +6, matched AccurateRip on all 12 tracks (v2 checksums, confidence 3 of 3), and XLD listed no alternate offset. That is one disc; V3 needs three. *Settled 2026-12-11: +6.* Two independent confirmations: the first test disc matched AccurateRip on all 12 tracks at +6, and the mechanism identifies itself as a GX50N, which XLD's list gives as +6. Every later rip that matches AccurateRip confirms it again; a run of mismatches on clean discs reopens it.
- **DR4 · Cache.** 768 KB is under the 2,750 KB below which XLD's cdparanoia mode defeats the cache without extra work. Confirmed by XLD's own cache measurement (V4). *2026-12-11:* that measurement found 18 sectors (41 KB) and that seeking backwards does not flush the cache (see the table above). Whether that warning matters for cdparanoia on this drive is part of V4. *2026-12-11:* Bin does not run the cache measurement as part of a rip (stock XLD doesn't either); it took 287 seconds, and the test disc was found out of the drive straight after it, cause unknown (stock XLD ripped the same disc afterwards without an eject). The backward-seek warning bears on how well re-reads work on a damaged disc, which G3 tests.
- **DR5 · C2 error pointers.** Used only if testing shows this unit reports them reliably (V4). Otherwise off, as in the user's earlier XLD rips. *Settled 2026-12-11: off,* XLD's default, untested on this unit. Revisit only if damaged discs are handled badly (G3).
- **DR6 · Replacing the drive.** A different drive, or new firmware, means re-running calibration and changing the constants. Bin says so in plain words when DR1 fails.

**Limits to be honest about.** A slim slot-loading drive is weaker at reading damaged discs than a full-size desktop drive. Bin makes this drive as good as it can be; it cannot make it better than a better drive. A disc this drive cannot read cleanly is reported as such (RP6), never papered over.

## The ripping core

Bin reuses the ripping core of [X Lossless Decoder](https://tmkk.undo.jp/xld/index_e.html) by tmkk, from source revision r663 (version 20250302), surveyed 2026-12-11:

| Part | XLD source | Kept |
|---|---|---|
| Drive access (IOKit, SCSI multimedia commands) | `XLDCDDABackend.c` | As is |
| cdparanoia III 10.2 | `paranoia/` | As is |
| Secure ripper engine | `XLDSecureRipperEngine.m` | As is |
| Ripper (offset, retries, test mode, cache analysis) | `XLDCDDARipper.m` | As is |
| AccurateRip lookup and checking | `XLDAccurateRipDB.m`, `XLDAccurateRipChecker.m` | Logic kept, its window removed |
| Per-track CRCs and AccurateRip checksums | `XLDTrackValidator.m` | As is (found to be needed in V1) |
| Rip result and log | `XLDCDDAResult.m` | Kept; log wording adapted (OUT8) |
| Cue sheet reading and writing | `XLDCueParser.m`, `XLDTrack.m`, `XLDDiscLayout.m` | `XLDTrack.m` built. `XLDCueParser.m` and `XLDDiscLayout.m` vendored but not built (V1). The rip's cue sheet is written by `XLDTrackListUtil` in `XLDCustomClasses.m` |
| FLAC output | `XLDFlacOutputTask.m` | Kept as is, as its own target (decided in V1, 2026-12-11) |
| MusicBrainz lookup | `XLDMusicBrainzRelease.m` | Rewritten in Swift against the current API (*proposed*) |

About 5,000 lines of C and Objective-C. Not kept: the 5,151-line main controller and its 149 interface files, every other decoder and encoder, the player, the burner, profiles, CDDB, Amazon and Discogs lookups.

**What is new:** the sequence that turns "a disc is in the drive" into "an album folder exists". In XLD that sequence lives inside the main controller, and XLD's command-line tool converts files but does not rip discs. Bin writes it fresh in Swift.

**Rules for the vendored code:**

- **CR1.** It is changed only as far as needed to compile on arm64 with a current compiler and to detach it from XLD's interface. The project targeted the 10.4 SDK and GCC 4.0 and uses manual memory management, so it is compiled without ARC, as it was written.
- **CR2.** Every change is a separate commit that says why. The untouched r663 files are committed first, so the difference from upstream is always one `git diff` away.
- **CR3.** No change to the read, re-read, jitter or AccurateRip logic unless a measured fault on this drive requires it, and then it is written up here.

**Changes made to the vendored files** (V1, 2026-12-11). The untouched r663 files are in commit `1a6854b` under `BinKit/Sources/XLDCore` and `BinKit/Sources/XLDFlacOutput`. Besides the files listed above, it holds what they need in order to build: `XLDTrackValidator`, `XLDCDDARippingSession.m`, `XLDGainAnalyzer`, `gain_analysis`, `ebur128`, `XLDCustomClasses`, `XLDLogChecker.h`, `XLDOutput.h`, `XLDOutputTask.h`, `XLD_Prefix.pch` and `XLDFlacOutput_Prefix.pch`. Since then:

1. `XLDAccurateRipChecker.m`: two `#import` lines removed, for `XLDecoderCenter.h` and `XLDController.h`. Nothing declared in either was used, and both belong to XLD's application (`7ff2bf2`).
2. `XLDAccurateRipChecker.m`: the one line in `-init` that loaded `ARChecker.xib`, its progress window, is removed. The window's outlets stay nil, so the calls that drive it do nothing (`4b88d36`).

That is all: no other vendored line is changed, and nothing in the read, re-read, jitter, cache or AccurateRip code (CR3). The rest of what was needed to compile is in the build settings, not the files (`0cc70be`). The core is compiled without ARC, with XLD's prefix header forced in, since SwiftPM has no prefix headers. `cachetest.c` is excluded because `XLDCDDARipper.m` includes it, as in XLD. The FLAC encoder is its own target with its own prefix header, as XLD built it as a plug-in. Its `XLDFormat` typedef can't share a target with the core's. `XLDCueParser` and `XLDDiscLayout` are vendored but not compiled: they need XLD's decoder plug-ins, and ripping never calls them. One symbol from XLD's `main.m`, `XLDDarkModeSupportEnabled`, is defined in Bin's bridge. libFLAC links from Homebrew for now (T7): dynamically until 2026-12-12, statically since (see [Releases](#releases)).

**Bin's own code around the core** (V2, 2026-12-11): `BinXLD`, a small Objective-C bridge compiled like the core, does what `XLDController` and `XLDConverterTask` did around it, in the same order. It exists because XLD's headers expose C structs of retained objects and public instance variables, which Swift can't use. The `bin` tool in Swift holds the rip sequence.

*Stages 3 and 4, 2026-12-11:* the Swift is now four library targets under `BinKit/Sources`, each with unit tests (55 in all, `swift test`), and `bin` is a thin command over them:

| Target | Holds |
|---|---|
| `BinRip` | The drive constants (DR2) and lock (DR1), the rip sequence and second read, outcomes (RP4), the log summary, re-rip (RP7), the working folder and placement (OUT7, OUT9-OUT11), the rip location setting (OUT1, OUT2), staying awake and ejecting (RP16) |
| `BinNaming` | Every naming rule (OUT3, OUT6, OUT8, OUT9, OUT12) |
| `BinMetadata` | The MusicBrainz disc ID and lookup (MD1-MD4), the Cover Art Archive (MD7, MD8), the tag set (MD5, MD6), CD-Text as a fallback (MD3) |
| `BinFLAC` | Bin's two libFLAC calls in C: writing tags, and decoding a file to the CRC of its audio (RP13) |

The bridge grew CD-Text, XLD's metadata for its cue sheet writer, the choice of XLD's gap mode, a cancel flag, and a silence check for audio before track 1. No vendored file changed for stages 3 and 4 (CR1-CR3). One fault in the bridge was found by the cancel test and fixed: an error made inside the read loop was freed before the caller saw it, so Ctrl-C crashed `bin`.

*AccurateRip was asked too early, fixed 2026-12-16 (bridge and Swift only; no vendored file changed, CR1-CR3).* XLD's `XLDTrackValidator` settles a track's AccurateRip answer the first time any of its AccurateRip getters is called, and a match at another pressing's offset needs the 2,352 samples after the track, which XLD hands over while the next track is being read. Bin asked for each track's result as soon as its own read ended, so the validator settled without those samples. A disc matching at offset 0 was unaffected (both test discs so far); a disc that only matches as a different pressing would have had its tracks read a second time and could have come out worse than stock XLD reports it. Now: `BinXLD -resultForTrack:settleAccurateRip:` returns the read's checksums and error counts without touching the AccurateRip getters; the rip settles a track once `-postTrackSamplesCommittedForTrack:` says the samples are in (in practice a moment into the next track), and for a track whose next track is not read (a failed read, a re-rip) `-commitPostTrackSamplesForTrack:from:` reads those 2,352 samples itself, the way `XLDConverterTask -convert` does for a skipped track. The window shows such a track as "Read" until its answer is in. This changes when AccurateRip is asked, not what is compared. *Not checked:* on a real disc. It needs one rip of each test disc (the outcomes must be the same as before) and, to see the fix itself, a disc that AccurateRip knows only at another pressing's offset, compared with stock XLD's log (G1).

*Re-rip, 2026-12-16:* a re-rip that is cancelled or fails in either read, or while tagging, now removes its hidden `.bin-rerip-N.flac` (it used to stay in the album), and a failure is noted in the log. If the new file can't be moved into place after the earlier one went to the Trash, the earlier one is put back. A track whose first read failed outright has no file, and could never be re-ripped ("No file for track"); it now can, with its name and tags taken from the album's fields (the app) or from the MusicBrainz release named in the log (`bin rerip`). `bin rerip` also printed no progress: its reporter was released as soon as it was made. *Not checked:* any of this on a disc.

`bin` commands: `rip`, `rerip <folder> --track N`, `lookup` (metadata and names without ripping), `drive` (identity, lock, constants; `--cache` for XLD's cache test, never part of a rip), `config`, `unfinished`. `--offset` and `--retries` remain as hidden overrides for testing.

**Licensing.** cdparanoia is LGPL 2.1. XLD's own files carry mixed notices and need a file-by-file review. The source notes that third-party access to AccurateRip is regulated. None of this blocks a private personal tool. All of it has to be settled before Bin is ever distributed or its repository made public. *Reviewed 2026-12-17, before making the repository public:* every part and its terms are now listed in `THIRD_PARTY.md`. cdparanoia's library files are LGPL 2.1, but `paranoia/cachetest.c` is GPL 2 or later and is compiled in through `XLDCDDARipper.m`, so a built Bin contains GPL code. XLD's tree has no license file and its headers say only "All rights reserved"; SourceForge lists Open Software License 3.0, the Hydrogenaudio wiki and MacPorts say GPL. Not settled: which of those tmkk intends (he hasn't been asked). AccurateRip's terms require prior agreement for any third-party program; none has been asked for. Publishing the source doesn't touch AccurateRip; handing out the app would, so the site stays unlisted with no download. *Changed the same day (the user):* the site is listed and offers the download, with links to the source and its licenses; AccurateRip's agreement and tmkk's answer are still open.

## Ripping requirements

- **RP1 · Secure mode always.** Every rip uses the secure ripper with cdparanoia, the cache defeated, and the calibrated offset. There is no burst or fast mode.
- **RP2 · AccurateRip.** Every track is checked against AccurateRip (v1 and v2 checksums), with the confidence count kept.
- **RP3 · A second pass when AccurateRip can't vouch for it** (*proposed*). If the disc is not in AccurateRip, or a track doesn't match, Bin reads that track again in test mode and compares CRCs. Discs that match AccurateRip are not read twice. *Built 2026-12-11:* the second read runs after the whole disc is copied, because XLD settles each track's AccurateRip result only once its neighbours are read; it uses XLD's test mode, so nothing is written.
- **RP4 · Three outcomes, never one checkmark for all of them** (W2):

  | Outcome | Meaning | Shown as |
  |---|---|---|
  | **ACCURATE** | Matches AccurateRip, with its confidence | ✓ and the count |
  | **CONSISTENT** | Not vouched for by AccurateRip, but two reads agree and no errors were reported | an outline mark, and the words |
  | **SUSPECT** | Read errors that were not resolved, two reads that disagree, or a mismatch with AccurateRip that a second read didn't explain | ✕ in the family's one red |

  An album's outcome is its worst track's. *Built 2026-12-11:* the rules are in `BinRip/Outcome.swift`. Two readings had to be chosen. A match "with a different offset" (another pressing in the database) counts as ACCURATE. A mismatch with AccurateRip where the second read agrees and no errors were reported is CONSISTENT only when no other track of the disc matches (the database may not have this pressing). *Decided by the user 2026-12-11:* when the disc's other tracks do match, a mismatching track is SUSPECT whatever the second read says, since two agreeing reads there more likely mean the drive misread the same way twice (track 7 of the second test disc). The first version of stage 3 called that case CONSISTENT. A track whose FLAC file doesn't decode to what was read (RP13) is SUSPECT even if AccurateRip matched.
- **RP5 · Errors are counted and kept.** XLD's per-track statistics (read errors, jitter, drift, dropped and duplicated bytes, damaged sectors) go into the log and are summarized on screen.
- **RP6 · A suspect track is kept, and marked.** Bin finishes the disc, keeps every file, and marks the album folder so it can't be mistaken for a clean rip (OUT9). The user decides whether to clean the disc and rip the track again.
- **RP7 · Re-rip one track.** A track can be ripped again without ripping the album again. The better result replaces the worse; the log records both. *Built 2026-12-11:* `bin rerip <folder> --track N` checks that the disc in the drive is the one in the folder's log (AccurateRip disc ID), rips the track beside the old file, keeps the old file's tags, and replaces it only if the new outcome is better (a tie keeps the earlier file); the old file goes to the Trash. The log gets XLD's log of the re-rip and a summary line that overrides the earlier one, and the album's `[SUSPECT]` mark follows the latest outcome of every track.
- **RP8 · Gaps.** Pregaps are detected. Each gap is appended to the end of the previous track, as XLD does by default and as the user's existing rips were made, so tracks play gaplessly and an album re-assembles to the original disc. *2026-12-11:* XLD has two "appended" modes, and stock XLD on this Mac uses "Analyzed, Appended (except HTOA)" (its log); the V2 spike used plain "Appended", which also puts audio before track 1 into track 1. Bin now uses XLD's "except HTOA" mode, so its log reads as stock XLD's, and audio before track 1 is handled by RP9. On the first test disc track 1 starts at 0, so the audio was the same either way.
- **RP9 · Hidden audio before track 1.** If the pregap of track 1 holds audio that is not silence, Bin says so and offers to save it as track 0 (*proposed*; open question 6). *Built 2026-12-11:* it is read and checked (largest sample value), reported on screen and in the log, and not saved, as the brief for stage 3 asked. Saving it waits on open question 6.
- **RP10 · What else the disc says.** ISRCs, the media catalog number, CD-Text and pre-emphasis flags are read. Pre-emphasis is recorded in the log, the cue sheet and a tag; the audio is not altered (open question 7).
- **RP11 · Data tracks.** On an enhanced CD the data track is skipped and noted in the log. *Built 2026-12-11; RP10 and RP11 are untested on a real disc* (the test disc has no CD-Text, ISRCs, MCN, pre-emphasis or data track).
- **RP12 · Encoding.** FLAC compression level 8, with libFLAC's own verification on, so every encoded frame is decoded and compared while it is written. FLAC is lossless: the level changes file size and encoding time, never the audio. "Maximum quality" therefore means a verified bit-exact rip, and level 8 is chosen for size. The slower exhaustive settings are not used (typically well under 1% smaller for several times the work).
- **RP13 · Proof after encoding.** After each file is closed, Bin decodes it and compares its CRC with the CRC of what was read from the disc. A file that fails is a failed track. *Built 2026-12-11:* after the tags are written, through libFLAC (with its MD5 check of the whole stream on), replacing the spike's call to the `flac` program. A failed file makes the track SUSPECT (RP4), and the file is kept (RP6).
- **RP14 · Nothing else touches the audio.** No resampling, no dither, no normalizing, no de-emphasis, no trimming of silence.
- **RP15 · Cancel is clean.** Cancelling leaves no album folder that looks finished (OUT10). *Built 2026-12-11:* Ctrl-C stops the read at the next 8,192-sample block, deletes the half-written track, remounts the disc and exits; a second Ctrl-C quits at once.
- **RP16 · The Mac stays awake** during a rip, and the disc is ejected when the rip ends (a setting, on by default). *Built 2026-12-11:* a power assertion against idle sleep for the length of the rip; `bin config eject on|off` and `--no-eject`. The disc is ejected only after a rip that finishes, not after a cancel or a failure.

## Files and folders

Bin's output should drop into the library with no renaming. The conventions below come from a survey of the library Cue plays (`Roon/Music` on the home server, read 2026-12-11): 2,363 album folders, 30,379 FLAC files.

### What the library does

| Convention | Count |
|---|---|
| Album folder is `Artist . Album (Year)` exactly | 2,285 of 2,363 |
| The same with a source tag after the year, such as `[SACD]` or `[HDtracks]` | 77 |
| Flat library: every album folder at the top level, no artist folders | all |
| Disc subfolders named `Disc N`, not zero-padded | 348 of 367 subfolders |
| Cover named `Cover.jpg` | 2,043 (`cover.jpg` 263) |
| Tracks named `NN - Artist - Title` | 983 albums |
| Tracks named `NN. Title` | 957 albums |
| Tracks named `NN Title` | 145 albums |
| Tracks named `NN - Title` | 113 albums |
| Albums that already hold an XLD log | 63 |

Also seen: edition notes in square brackets after the title and before the year (`Hours... [Expanded Edition] (1999)`, 35 Deluxe Editions, 17 Remastered); several artists joined with commas (`1788-L, Tynan . A B Y S S (2018)`); compilations under `Various Artists`; soundtracks filed under the film (`Trainspotting . Soundtrack (1996)`); a slash in a name kept as a slash (`AC/DC` in Finder, 13 folders); question marks and quotation marks kept as they are.

Track names are the one place the library has no single convention: the two common forms are nearly tied, and they come from where the music was bought, not from a choice. Bin has to pick one. The newest albums in the library use `NN. Title` (and `NN. Artist - Title` on the Trainspotting soundtrack), so that is the proposal.

### What Bin writes

```
<rip location>/
  Culture . Baldhead Bridge (1978)/
    01. Behold I Come.flac
    02. Zion Gate.flac
    ...
    Cover.jpg
    Culture - Baldhead Bridge.cue
    Culture - Baldhead Bridge.log

  Various Artists . Give 'Em The Boot (1997)/
    01. Rancid - The Brothels.flac
    02. The Slackers - Watch This.flac
    ...

  David Bowie . Hours... [Expanded Edition] (1999)/
    Cover.jpg
    Disc 1/
      01. Thursday's Child.flac
      ...
      David Bowie - Hours... (Disc 1).cue
      David Bowie - Hours... (Disc 1).log
    Disc 2/
      ...
```

- **OUT1 · Rip location.** A folder chosen in Settings and shown in the main window, where it can be changed before a rip starts. Default `~/Music/Bin` (*proposed*). Any local or mounted volume is allowed. If the location is missing or not writable when a disc is inserted, Bin says so before the rip, not after. *Built 2026-12-11:* `bin config rip-location <folder>`, stored in `~/Library/Application Support/Bin/config.json`; `--out` overrides it for one rip. Bin refuses a location inside the music library (`/Volumes/Roon`).
- **OUT2 · Space check.** Before ripping, Bin checks for room for the whole disc uncompressed (about 10 MB a minute), and says how much more is needed if there isn't. *Built 2026-12-11:* before the MusicBrainz lookup.
- **OUT3 · Album folder:** `Artist . Album (Year)`. An edition note, when the release has one, goes in square brackets after the title: `Artist . Album [Edition] (Year)`. The artist is the album artist; several are joined with commas; a compilation is `Various Artists`.
- **OUT4 · The folder name is shown before the rip, and can be edited.** Bin fills it in from the metadata, and the user can change artist, album, edition and year in place, with the resulting folder name shown live. This is how the library's own exceptions are made (a soundtrack filed under its film). *In `bin` (2026-12-11):* the folder and file names are printed before the rip starts, and `--artist`, `--album`, `--edition`, `--year` change them (MD4); `bin lookup` shows them without ripping. The edition comes from the release's MusicBrainz disambiguation when it reads like one ("Expanded Edition", "2009 remaster"); MusicBrainz has no edition field, so expect to fill it by hand.
- **OUT5 · Year.** The year the album was first released, with this edition's own date kept in the tags (*proposed*; the library does both, open question 3).
- **OUT6 · Tracks:** `NN. Title.flac`, two digits, three for a disc with 100 tracks or more. When the track artists differ across the album: `NN. Artist - Title.flac` (*proposed*; open question 1).
- **OUT7 · Several discs.** A release with more than one disc gets `Disc 1`, `Disc 2` inside the album folder, not zero-padded, with track numbers starting again at 01 on each. Each disc is ripped separately; Bin recognizes a later disc of an album whose folder is already in the rip location and adds to it. A one-disc release has no disc folder. `Cover.jpg` sits in the album folder. *Built 2026-12-11:* the album folder is recognized by name, with or without `[SUSPECT]`; an existing `Cover.jpg` is kept. Tested by unit tests only (no multi-disc set ripped yet, G6).
- **OUT8 · Cue sheet and log**, beside the tracks they describe, named `Artist - Album` (with `(Disc N)` when there are several). The cue sheet refers to the track files and records gaps, indexes, ISRCs, the catalog number and flags. The log keeps XLD's layout (drive, settings, table of contents, per-track CRCs, AccurateRip results, error statistics), names Bin and the XLD core revision as its author, and is UTF-8. *Built 2026-12-11:* the cue sheet is XLD's own writer's (`XLDTrackListUtil`), written only when every audio track was ripped. The log is XLD's, with three changes: its first line names Bin and the core ("Bin version 0.0.1 (X Lossless Decoder r663 core)"), the drive is named as in DR1, and file paths are the final ones. Below it Bin adds a summary: disc IDs, what the disc carried (RP10, RP11, RP9), the metadata source, and one line per track with its outcome, which `bin rerip` reads back.
- **OUT9 · A suspect rip says so in its name.** If any track is SUSPECT, the album folder is written as `Artist . Album (Year) [SUSPECT]` until every track is re-ripped clean (*proposed*; open question 8). *Built 2026-12-11:* for a multi-disc album, the mark is on the album folder if any disc is suspect. Tested by unit tests only: no damaged disc yet (G3).
- **OUT10 · Finished or absent (T4).** Bin rips into a hidden working folder in the rip location and renames it into place only when every file is written, verified and flushed to disk. A cancelled rip, a crash or a power cut leaves the working folder, which Bin offers to resume or remove at next launch, and never a folder under the album's name. *Built 2026-12-11:* the working folder is `.bin-unfinished-<date>-<id>` in the rip location; every file and folder in it is flushed to the disk itself (`F_FULLFSYNC`) before it is renamed. `bin rip` mentions unfinished rips; `bin unfinished --remove` moves them to the Trash. Resuming is not built.
- **OUT11 · Never overwrite.** If the album folder already exists, Bin asks: keep both (the new one gets a number), replace, or cancel. Replacing moves the old folder to the Trash. *Built 2026-12-11:* `bin rip` stops and says so unless given `--keep-both` (the new folder is named `… (1999) 2`) or `--replace`. The check is made again at the moment of the rename.
- **OUT12 · Characters.** Names are kept as the metadata gives them, as the library does: a slash stays a slash in Finder, and question marks and quotation marks stay. Only what macOS can't store is changed: a colon (open question 4), a leading dot, and a name over 255 bytes, which is shortened at a word. *Measured 2026-12-11* (read-only survey of the first FLAC's tags in each of the library's album folders): of 100 albums whose ALBUM tag has a colon, 46 drop it, a colon and space becoming a space (`Danzig II: Lucifuge` is `Danzig II Lucifuge`); 16 use `- `; 3 use ` - `; 2 use ` . `; the other 33 were renamed by hand (part of the title dropped or moved). A colon between characters (`76:14`, `Toy:Box`) mostly became `-`. Bin follows the majority: `: ` becomes a space, any other colon becomes `-`. All naming rules are in `BinKit/Sources/BinNaming/Naming.swift`.
- **OUT13 · Nothing else is written.** No playlist files, no `.DS_Store` housekeeping, no text files of album notes.

## Metadata and artwork

- **MD1 · Lookup by the disc itself.** Bin computes the MusicBrainz disc ID from the table of contents and asks MusicBrainz for matching releases. No fingerprinting and no typing to find a disc. *Built 2026-12-11:* new Swift code (`BinMetadata`) against MusicBrainz's current web service: the disc ID (checked against a disc ID MusicBrainz lists), then MusicBrainz's lookup by TOC when the ID itself isn't attached to a release. Requests are spaced over a second apart, retried with a pause when MusicBrainz answers "busy" (503), and send a generic User-Agent (`Bin/0.1 (personal CD ripper)`) with no personal details.
- **MD2 · One match is used; several are offered.** When more than one release shares the table of contents (a reissue, another country's pressing), Bin lists them with what tells them apart (year, country, label, catalog number, barcode) and the user picks. The barcode on the case settles it. *Built 2026-12-11:* `bin rip` lists them with date, country, label, catalog number, barcode, disc count and format, and asks for a number when run in a terminal; otherwise, or to skip the question, `--release <mbid>`.
- **MD3 · No match.** Bin falls back to CD-Text if the disc has it, otherwise to blank fields, and the user types. A rip never needs the network: offline, the fields are blank, AccurateRip is skipped, and every track gets the second pass (RP3). *Built 2026-12-11:* `--offline`, or automatically when MusicBrainz doesn't answer.
- **MD4 · Everything is editable before the rip:** album artist, album, edition, year, genre, and each track's title and artist. Edits apply to the tags and to the names together (OUT4). *Built 2026-12-11:* flags `--artist`, `--album`, `--edition`, `--year` (folder), `--date` (DATE tag), `--genre`, and `--title N=…`, `--track-artist N=…` per track.
- **MD5 · Tags written** (Vorbis comments): `TITLE`, `ARTIST`, `ALBUM`, `ALBUMARTIST`, `TRACKNUMBER`, `TRACKTOTAL`, `DISCNUMBER`, `DISCTOTAL`, `DATE` (this edition), `ORIGINALDATE`, `GENRE`, `LABEL`, `CATALOGNUMBER`, `BARCODE`, `ISRC`, `COMPILATION` for a Various Artists release, and the MusicBrainz identifiers for the release, release group, recording, track and artists. These are the fields Cue reads (Cue PRD LB4, LB5, LB10), plus the identifiers that let Cue or anything later match the album without guessing. *Built 2026-12-11:* written by Bin through libFLAC after XLD's encoder closes the file, replacing XLD's own tags; also `PRE_EMPHASIS=1` when the disc flags it (RP10), `MUSICBRAINZ_DISCID`, and `ENCODER=Bin 0.0.1 (X Lossless Decoder r663 core)`. The disc's own ISRC wins over the database's.
- **MD6 · Genre.** MusicBrainz genres are filled in when the release has them, and the field is always editable. Bin doesn't invent one. *Built 2026-12-11:* the release's most-voted genre, else its release group's, in title case.
- **MD7 · Cover.** The front cover from the Cover Art Archive for the chosen release, saved as `Cover.jpg` at the size it is published, up to 3,000 pixels on its long side. The user can replace it by dropping an image on the cover before or after the rip. Not embedded in the track files (*proposed*; the library's files rely on `Cover.jpg`; open question 5). *Built 2026-12-11:* a JPEG within the limit is saved byte for byte; anything else is re-encoded, scaled down to 3,000 px when larger. Tested by unit tests only: the first test disc's release has no cover in the archive (MD8 was exercised instead).
- **MD8 · No cover found.** The album is ripped without one and the window says so; it is not a failure.
- **MD9 · Volume leveling tags.** Not written in the first release (*proposed*; open question 9).

## Product experience

Bin should feel like Cue's sibling: the same dark canvas, the same type, the same pixel instruments, the same voice. Rune's PRD §0 (Family DNA) collects the family's principles (V1-V14, W1-W8); Cue's C-table records where Cue departs from them. Bin adopts Cue's decisions unless listed otherwise here. The look is to be settled with the user from mockups before any interface is built, as Cue's was.

| ID | Decision | From |
|---|---|---|
| **B1** | **Dark only.** Canvas #0A0A0A, panels #0D0D0D, the family greys (border #2B2B2B, bright #F0F0F0, dim #7D7D7D, off #262626). No light mode. | Cue C1 |
| **B2** | **Accent: banast.as yellow #FCCD03,** for what is live or proven: the track being read, lit progress cells, ACCURATE, the Rip button. | Cue C4 |
| **B3** | **One red, #B35C5C, for failures only:** SUSPECT, read errors, a wrong drive. #C98080 for failure text on dark. | V3 |
| **B4** | **Type.** Interface labels in SF Pro capitals, 10-12 points, tracked 8%. Album, artist and track names in SF Pro in their own case, never in pixel type. Silkscreen for headings and badges. VT323 for numerals, times, CRCs, speeds and telemetry. | Cue C8 |
| **B5** | **One window, no sidebar.** Bin has one job and one disc at a time, so it has none of Cue's navigation. The window is the cover, the album's fields, the track list and the instrument. Settings, menus, sheets and alerts stay stock macOS, dark. *Built 2026-12-11:* Settings holds the rip location and the eject switch, kept in BinKit's `config.json` (shared with `bin config`) rather than the app's defaults, so the two never disagree. The window buttons are the standard ones, moved to sit centred in the 40-point strip. | Departs from Cue C2 |
| **B6** | **The instrument is the rip.** A panel in the register of Cue's player bar (#050505, darker than the page). Progress in 4×10 cells, never a smooth bar. One telemetry line in VT323 capitals with middle dots: track, position, read speed, re-reads, time left. Each finished track gets its outcome as a glyph and a word (V4, RP4). | Cue C5, V6, W5 |
| **B7** | **A map of the disc** (*proposed*). The disc drawn as a grid of pixel cells from the inner edge to the outer, each cell a run of sectors: off until read, lit when read clean, dim when it needed re-reads, red where the drive gave up. It shows where on the disc the trouble is, which a per-track list can't, and it is the one piece of motion in the window. *Dropped 2026-12-11 (the user's call, from the mockups):* no separate disc map. Each track's row carries its own progress cells, lit as read, grey where a sector needed re-reads, red where the drive gave up, and they stay on the done screens; the instrument keeps one row of cells for the whole disc. *Built 2026-12-11* from per-block progress XLD already counts (no change to its reading): a re-read or a failure is marked at the middle of the 8,192-sample block where XLD counted it, so a grey or red cell is placed to within a block (about 0.2 s), and cdparanoia reading ahead can move it a little further. | V7, V14 |
| **B8** | **Motion only while ripping.** Cells fill as sectors are read; nothing moves while Bin waits for a disc or a decision. Reduce Motion stills it. *One exception, added 2026-12-11 (the user's pick from `design/prototypes/`):* the Rip button tears. Hovering opens a notch at its top edge, pressing runs the tear to the bottom and slips the halves, and letting go parts them while three pixels drop from the seam; the rip starts about a quarter of a second later. It moves in whole points, plays once per hover, and under Reduce Motion is drawn still with the rip starting at once. Built in `Bin/Theme/Controls.swift` (`RipButton`, in commits cdaa55e and 1c779d4); the user tried it in the app and approved the timing. No other button has an effect. | Cue C9, V7 |
| **B9** | **Fixed geometry.** Counts and times are zero-padded and the instrument keeps its height and rows in every state, with "—" where a value doesn't apply. | V10 |
| **B10** | **Quiet status.** No alert when a rip finishes clean. A notification says what was made and how far it was proven; one with a problem plays the default sound. The Dock tile shows pixel progress and a ✓ or ✕ that stays until the window is seen. *Built 2026-12-11:* the Dock tile's progress cells work. The notification doesn't yet: macOS refuses it for the locally signed build (2026-12-12; see Delivery sequence, stage 6). | V8, V11, V13 |
| **B11** | **App icon.** The family's recipe: near-black fill, one pixel layer, glass off. The art is to be drawn with the mockups. *2026-12-11:* the app ships a placeholder (the 13×13 pixel disc in grey with a yellow centre on near-black, from `scripts/make-placeholder-icon.swift`); the real art is still to be drawn. *Drawn 2026-12-17:* the disc, solid with its centre hole, over the family mark, by the family's recipe (ghosts, a slice, scanlines, washes), with the mark's last cell lit in Bin's yellow where Blit, Rune and Cue have cyan (the user, from four mocked options: `design/mockups/6-app-icon-options.html`). `scripts/make-icon.swift` writes `Bin/AppIcon.icon` and the site's `icon.svg` and `favicon.svg`; the asset catalog and the placeholder's script are gone. In the app from the next release after 0.0.3. | V11 |

**The states of the window:**

1. **No disc.** One line: "Insert a CD". The rip location and the drive's name and firmware, so it is clear Bin sees the right drive.
2. **Disc read.** Cover, album fields, track list with lengths, and the folder name it will make (OUT4). If several releases match, the picker comes first (MD2). The Rip button.
3. **Ripping.** The instrument and the disc map. Each track's row fills, then shows its outcome. Cancel.
4. **Done.** The album's outcome in words (W1, W2): "12 tracks · ACCURATE · confidence 14 or better", or what went wrong and on which tracks. Show in Finder. Re-rip for a suspect track (RP7). The disc ejects (RP16).

**Voice** (W1-W8): literal and specific; never more than was proven. "TRACK 07 · 3 RE-READS · ACCURATE (9)". "Not in AccurateRip · read twice, both reads agree." "This is a Pioneer DVR-TS08, not the Apple SuperDrive Bin is calibrated for. Bin won't rip with it."

**Keyboard and accessibility:** Return starts the rip, ⌘. cancels, ⌘E ejects. Every glyph is spoken as its word; outcomes never rely on color alone (V4).

## Privacy

Bin sends the disc's table of contents to MusicBrainz and AccurateRip to identify and verify it, and fetches the cover from the Cover Art Archive. A copy installed in /Applications also asks bin.floor1point2.com for updates once a day (Sparkle; Settings turns it off). Sparkle's system profile is off, so the request carries only what any HTTP request does. Nothing else leaves the Mac: no file paths, no account, no analytics. Offline, Bin still rips (MD3).

## Technical validation before committing to architecture

As Blit and Cue (T3): spikes first, each with a "done when" line, results written back here with dates. The audio CD in the drive on 2026-12-11 (12 tracks, 33:43) is the first test disc.

| | Spike | Done when | Result |
|---|---|---|---|
| **V1** | **The core builds.** Compile the kept XLD files and libFLAC for arm64 as a `BinKit` target. | It links with no changes to ripping logic (CR3), and the list of changes that were needed is written here. | **Done, 2026-12-11.** `swift build` succeeds in `BinKit/` (Xcode 27.2, Swift 6.4.2, arm64). It took two changes to one vendored file, neither in ripping logic; both are listed under [The ripping core](#the-ripping-core). libFLAC is Homebrew's for now. |
| **V2** | **A headless rip.** `bin rip` reads one disc to FLAC from the command line. | Decoded audio matches stock XLD's rip of the same disc on the same drive, track for track, by CRC. | **Done, 2026-12-11: matches stock XLD.** The same disc was ripped the same day in stock XLD 20250302 (157.2) on the same drive (CDParanoia III 10.2, offset 6, C2 off, gaps appended). All 12 tracks are identical: the CRC32 in the two logs, the sample counts, and the audio MD5 in each FLAC file agree, and a fresh decode of both sets gives the same bytes. Both report every track accurately ripped (AccurateRip v2, confidence 3). Two differences in the logs, neither in the audio: stock XLD names the drive "Apple SuperDrive (revision 2.03)" where Bin's log names the mechanism (see The drive), and XLD's gap status reads "Appended (except HTOA)" where Bin's reads "Appended". As first recorded: `bin rip --offset 6` ripped the first test disc (AccurateRip disc ID `000efdf1-008e06b1-9707e70c`) in cdparanoia mode with 20 retries, to FLAC at level 8 with verification on, in 17 minutes. All 12 tracks were "Accurately ripped (v2, confidence 3/3)", with no read, jitter, drift or skip errors and no inconsistent sectors. Every file's decoded audio has the same CRC32 as XLD's CRC of the audio read, and `flac -t` passes. Per-track CRC32: 49A55E2C, 2422AD4C, 62F5500C, 1D06DB43, 45C51C85, 21F0636E, 9AC886AF, 0181F572, 2E1624A5, 9379CFE5, 4BA8C944, EBB5F3BB. Not measured: stock XLD isn't installed on this Mac, so there's no XLD rip of this disc to compare against. Matching AccurateRip shows the audio agrees with other rippers' results, but the comparison with XLD that this row asks for is still open. `bin drive` ran too (see [The drive](#the-drive)). |
| **V3** | **Read offset.** Rip at least three discs that are in AccurateRip. | All three match AccurateRip at one offset, and that offset is recorded in DR3. | **Settled, 2026-12-11.** One disc matched at +6 and the mechanism is listed at +6 (DR3). The other two discs were dropped as a separate step (the user's call): ordinary ripping confirms the offset from here on. |
| **V4** | **Cache and C2.** Run XLD's cache measurement; rip a scratched disc with C2 on and off. | DR4 and DR5 state what was measured and what was chosen. | **Cache measured 2026-12-11 (DR4). The C2 test was dropped** (the user's call, 2026-12-11): C2 stays off (DR5). |
| **V5** | **Read speed.** Rip the same discs at the speeds the drive accepts. | The speed with the fewest re-reads and a sensible rip time is recorded in DR2. | **Dropped** (the user's call, 2026-12-11): XLD's default speed gave a clean rip. Revisit if rips are slow or error-prone. |
| **V6** | **A bad disc.** Rip a disc known to be damaged. | Bin reports SUSPECT on the tracks XLD also flags, finishes the disc, and nothing hangs. | **Deferred to acceptance** (2026-12-11): it is G3, run once the rip sequence exists or when a troublesome disc turns up. |
| **V7** | **Metadata.** Look up ten of the user's discs by disc ID. | The count found, the count needing a choice between releases, and the count with a cover are written here. | **2 of 10, 2026-12-11.** Both Tree albums found, each as one release by TOC match (neither disc ID is attached in MusicBrainz), no choice needed; 1 of 2 with a cover. `bin lookup` runs the lookup without ripping, for the other nine. |

## Release acceptance

- **G1.** Ten discs ripped with Bin and with stock XLD give identical audio, by CRC, on every track.
- **G2.** Every one of those that is in AccurateRip is reported ACCURATE.
- **G3.** A damaged disc is reported SUSPECT on the right tracks, and its folder is marked (OUT9).
- **G4.** A disc not in AccurateRip gets its second pass and is reported CONSISTENT, not ACCURATE.
- **G5.** Each finished album folder is moved into the library without renaming anything, and Cue imports it with the right artist, album, year, track order and cover.
- **G6.** A multi-disc release ripped across two sessions lands in one album folder with `Disc 1` and `Disc 2`.
- **G7.** Cancelling, force-quitting and pulling the USB cable mid-rip each leave no folder under the album's name (OUT10).
- **G8.** With another drive attached instead, Bin refuses to rip (DR1).
- **G9.** With the network off, Bin rips, asks for the fields, and reports CONSISTENT.
- **G10.** Twenty discs in a row without opening XLD.

## Delivery sequence

1. **Proof of concept.** V1 and V2: the core builds and one disc rips from the command line.
2. **Calibration.** Settled 2026-12-11 without a separate run: the drive constants are set (DR2) from the proof of concept; the damaged-disc test moved to acceptance (G3).
3. **The rip sequence.** Gaps, AccurateRip, the second pass, outcomes, the log and the cue sheet, all in `bin` (RP1-RP16, OUT8). **Built 2026-12-11.**
4. **Files and metadata.** MusicBrainz, the cover, tags, naming, the working folder (MD1-MD9, OUT1-OUT13). V7. **Built 2026-12-11; V7 has two discs of ten.**

   *Verified 2026-12-11 on the first test disc,* with `bin rip` and no flags: the drive lock passed; MusicBrainz found one release (by TOC, not disc ID); all 12 tracks ACCURATE (AccurateRip v2, confidence 3/3), no second read needed, every decoded file matching the CRC read; 441 seconds from start to finish (the V2 spike took 17 minutes; tracks 9 to 12 were the slow ones then and not now, cause not known). Against stock XLD's rip of the same disc (`rips/xld/`), every track is bit-identical, by FLAC MD5 and by a fresh decode. The folder is `Tree . Plant a Tree or Die (1994)` with `01. Freedom Rock.flac` … `12. Save the Whales.flac`, `Tree - Plant a Tree or Die.cue` and `.log`, and no `Cover.jpg` (the release has none in the archive, MD8). Tags carry every MD5 field the release has. The log reads "Gap status : Analyzed, Appended (except HTOA)" and names the drive as stock XLD does. `bin rerip … --track 6` read the track again, found it ACCURATE again, kept the earlier file and logged both; the disc then ejected (RP16). Ctrl-C partway through track 4 (after a fix, see The ripping core) exited at once, left nothing under the album's name and only a hidden `.bin-unfinished-…` folder, and remounted the disc.

   *Second disc, 2026-12-11* (Tree, *Downsizing the American Dream*, 1996, AccurateRip `00146c29-00d8aba2-c0092b0e`): MusicBrainz found one release (TOC match) and the Cover Art Archive had a 500×488 front, saved byte for byte as `Cover.jpg`. 12 of 14 tracks ACCURATE (v2, confidence 6/6). Tracks 4 and 7 don't match AccurateRip, with no read errors reported, so both got the second read (RP3): track 4's two reads disagree (85FA7621, 59B24D08), so SUSPECT; track 7's agree (54D71384), so CONSISTENT under the first reading of RP4, SUSPECT under the rule decided afterwards (its log still says CONSISTENT; the album was SUSPECT either way). The album is SUSPECT and its folder `Tree . Downsizing the American Dream (1996) [SUSPECT]` (OUT9). XLD's own AccurateRip summary marks the same two tracks NG. 573 seconds. This is the first real run of the second read, SUSPECT and the mark; the disc is not visibly damaged as far as known. No stock XLD rip of it to compare. **The disc then left the drive** before `bin rerip --track 4` could run. What ran just before: `bin rip --out rips/stage3 --no-eject` ended (its last drive action is closing XLD's session and `diskutil mountDisk`; with `--no-eject` Bin never ejects), then only reads of the album folder. No system log entry shows the eject. It is the second time (see DR4); the first test disc stayed in after the same command. Cause unknown: check the drive, the USB connection, or whether it was taken out by hand.

   *What the second disc shows about RP4:* track 7 matches neither AccurateRip version while every other track matches at 6 of 6, so this pressing is in the database and "a pressing the database doesn't have" can't explain it. Two agreeing reads of a mismatching track more likely mean the drive misreads the same way twice. So an AccurateRip mismatch on a disc whose other tracks match is now SUSPECT, whatever the second read says; CONSISTENT only when no track of the disc matches (decided by the user 2026-12-11, in code and tests the same day; see RP4).

   *Verified by tests only:* the `[SUSPECT]` mark coming off after a clean re-rip and CONSISTENT on a disc not in AccurateRip (G4), multi-disc folders (G6), the drive lock refusing another drive (G8), offline rips (G9 is `--offline`, not run on the drive end to end), CD-Text, ISRCs, MCN, pre-emphasis, data tracks and audio before track 1 (the test disc has none of them), and resizing a cover over 3,000 px.

   *Requirements found wanting, 2026-12-11:* RP4 didn't say what an AccurateRip mismatch with two clean, agreeing reads is; now decided (see RP4). OUT10's "offers to resume" isn't built: `bin` only lists and removes unfinished rips. OUT4 assumes an editable name before the rip; the command line can only take flags, so it waits for the app. MD1: this disc's disc ID isn't in MusicBrainz, so lookups depend on the fuzzy TOC search, which may offer wrong releases for other discs; worth submitting disc IDs as discs are ripped. MusicBrainz answered "busy" (503) several times to the generic User-Agent; Bin retries, but a lookup can take a minute.
5. **Mockups.** The window's states and the instrument, settled with the user (B1-B11). **Approved 2026-12-11.** Nine screens, kept in `design/mockups/` as HTML and PNG and on a private canvas ([Bin: mockups](https://claude.ai/artifact/Xwh1kjYFLayDxMt5A8wPJD)): no disc, disc read, choose a release, ripping, done (accurate, consistent, suspect), wrong drive, and a sheet of palette, type and glyphs. Built from Cue's theme values. The window is 920 by 660 with a 40-point title strip, the cover and fields on the left, tracks on the right, and the instrument along the bottom; each track row carries its own cells (B7). The second and third rows of the release picker are invented examples. Not mocked: Settings (stock macOS) and the app icon.
6. **The app.** The interface over the finished engine. **Built 2026-12-11.** SwiftUI, macOS 27, Swift 6, Apple silicon, not sandboxed, in a hand-written `Bin.xcodeproj` over the BinKit package as Cue's is; `scripts/build-bin.sh` builds it (signed to run locally only, hardened runtime off so the Homebrew libFLAC loads; since 2026-12-12 Release builds are signed with the team and the hardened runtime, and libFLAC is linked statically: see [Releases](#releases)), `scripts/check.sh` runs the tests and the build. Fonts (Silkscreen, VT323) and their OFL texts copied from Cue under Bin's own names. The engine gained a progress interface only: per-block counts XLD already keeps (done, re-reads, failures), passed up through Bin's bridge to a reporter; XLD's read, re-read, jitter, cache and AccurateRip code is unchanged (CR3). All drive work runs on one thread of its own (XLD's AccurateRip lookup runs a run loop), the window on the main thread (T5); disc insertion and removal come from DiskArbitration and the drive from IOKit notifications, not polling. Debug builds take `-BinState <state>` to show any screen from fixed data without touching the drive, `-BinSnapshot <png>` to draw the window to a file and quit, and `-BinRipLocation <folder>` to rip somewhere for one run without saving it.

   *Verified on the drive, 2026-12-11,* driving the window as a person would (clicks and keys, rips into `rips/app`):
   - No disc: the drive found by name and firmware, "Insert a CD".
   - Second test disc: read (the pregap and ISRC pass takes about a minute on this drive), MusicBrainz and the cover found, Rip. **Cancel** partway through track 1 took effect in about 25 s (at the end of XLD's current read), went back to the album with "Cancelled · nothing was put under the album's name", and left only the empty hidden working folder (G7, cancel only). **Full rip** started with Return: 12 tracks ACCURATE (6), tracks 4 and 7 SUSPECT, folder marked, disc ejected, about 10 minutes; all 14 files identical by FLAC MD5 to `bin`'s rip of the same disc. **Re-rip of track 4** with the disc out: the window asked for the disc and started by itself when it went in; the new read matched AccurateRip (v2, 6/6) and replaced the SUSPECT file. The folder stays `[SUSPECT]` for track 7, as it should.
   - First test disc: Edition set to "App Test" in the window changed the folder preview at once and the folder made (`Tree . Plant a Tree or Die [App Test] (1994)`); edition is a folder note only (OUT3), so no tag carries it. 12 tracks ACCURATE (3), 0 re-reads, 7:50; **all 12 files bit-identical to stock XLD's** (`rips/xld/`) by FLAC MD5.
   - Found and fixed on the drive: the cells didn't line up down the list; between tracks the telemetry fell back to the start line; the done line gave one reason for two SUSPECT tracks with different reasons; after a re-rip the row showed the old read's confidence; and the re-rip's log summary said "Album : ACCURATE" while another track was still SUSPECT (BinKit, now with a test). The log written before that fix still has the wrong line.

   *Seen only in debug states* (`-BinState`), each drawn and compared with its mockup: several releases (the picker), CONSISTENT, wrong drive, and SUSPECT from unresolved sectors. They match the mockups in layout, type and colour, except: the snapshots don't draw the window buttons; "No cover" stands where the mockups show a cover placeholder; and the instrument's cells mark every re-read and failure where the mockup shows one red cell.

   *Keyboard and Settings, checked 2026-12-11 with real keystrokes on the first test disc:* Return started the rip; ⌘. cancelled it partway through track 6 within 3 s, nothing under the album's name and the tracks read so far left in a hidden `.bin-unfinished-…` folder (OUT10); ⌘E ejected the disc and the window went back to "Insert a CD"; ⌘, opened Settings and ⌘W closed it. Show in Finder is ⇧⌘R. Settings is stock and dark: Choose… opens the folder panel ("Rip Here"), and the eject switch writes BinKit's `config.json`, which `bin config` then reports. The app reads that file at launch only, so a change made with `bin config` while the app is open shows after a restart.

   *Checked 2026-12-12, first test disc:*
   - **Cover drop (MD7):** a JPEG dragged from Finder onto the cover became the album's `Cover.jpg` byte for byte (600 px, so not resized).
   - **An album already there:** the alert names the folder and offers Keep Both, Replace and Cancel. Keep Both made `… [App Test] (1994) 2` beside the earlier folder; Replace put the new rip under the name and the earlier folder went (to the Trash, as the alert says; the Trash itself wasn't readable to check). Both rips bit-identical to stock XLD again.
   - **Glyphs spoken as words:** read through the accessibility API. Each track row reads as one line ("09, Surf Aids, Track 9 read: 100 percent, 3 re-reads, 3 failed sectors, Suspect, length 04:21"); the cover, headings, fields, the drive and the badge read as words. Found and fixed: the cells' re-reads and failures weren't spoken at all (SwiftUI dropped their value), so a SUSPECT row said only "Track 9 read". Not tried with VoiceOver itself.
   - **Dock tile (B10):** pixel progress cells under the icon during a rip, seen. The ✓ or ✕ after a rip in the background is not confirmed: Bin was the active app again by the time the Dock was looked at, and the mark clears then by design.
   - **Notifications (B10): not working.** macOS refuses them for this build without asking ("Notifications are not allowed for this application"; no prompt appears). Most likely because the app is signed to run locally only, with no developer identity; to be tried again when the app is signed for release.

   *From the user's screenshots of the second test disc, 2026-12-15:*
   - **Long album names were cut off.** The Album field showed "Downsizing the American D": a one-line field clips mid-word with no ellipsis. *Fixed 2026-12-15:* the details fields wrap to a second line and stop there; a line break pasted or typed into one becomes a space, since each is one line in the tags and the folder name. Checked in the live window from debug states (`-BinAlbum` sets a long title): this album's name wraps onto two lines, a much longer one stops at two with the whole name in the Folder line, and a short one looks as before. Not checked: that Return in a focused field still starts the rip, as it did before.
   - **The disc row's dark gaps during a re-rip are not errors.** A re-rip starts its track's cells again, so that track's share of the instrument's row is dark (not read) until it is read again, and the marks from the earlier read go with it. Shown correctly for tracks 04 and 07.
   - **Track 07's re-rip left no result.** The screenshots show one under way, but the album's log has only the re-rip of track 04 (2026-12-11, ACCURATE 6/6, CRC32 5A679AC5, different from both earlier reads), and a finished re-rip is always logged, kept or not (RP7). So it was cancelled or failed; which isn't known. Track 07 is still SUSPECT, from its first rip only.


   *From a review of the build, 2026-12-16.* Changed, built and looked at in debug states; none of it has been through a rip yet:
   - **Re-rip.** Putting the cleaned disc back on a SUSPECT done screen keeps that screen when it is the same disc (by AccurateRip disc ID), whether Re-rip was clicked first or not; it used to be read as a new disc and the re-rip was gone. A re-rip ejects only when nothing is SUSPECT any more. With more than one suspect track the button is "Re-rip N Tracks", which reads them one after another (each also has its own item in the Disc menu and the row's menu). The done screen always has Show in Finder, as a folder button beside Re-rip. Recognising such a disc in a later session, from the log on disk, is not built.
   - **Sets.** MusicBrainz's medium is chosen by disc ID, else by track count and then by track lengths (two discs of a set with the same number of tracks both got disc 1's titles and folder when the disc ID wasn't attached). A DVD or Blu-ray in the release no longer counts as a disc (OUT7). Year shares its row with "Disc N of M", editable, for a set MusicBrainz doesn't have.
   - **Names.** The album folder's name is cut so that ` [SUSPECT]` and Keep Both's number still fit in 255 bytes, and the cue sheet's and log's base so that the extension does (OUT12); before, a name at the limit failed after the disc was read. "Vol. 2" at the end of a long name is no longer taken for an extension. Only `Disc N` counts as a disc folder, not any album starting "Disc ".
   - **The lookup** runs off the drive's thread, so Eject answers at once, and Enter by Hand is offered while it runs. The fields can be typed in once it has answered or been skipped (typing during it used to be overwritten). Disc > Choose Another Release… goes back to the list. A disc with no audio tracks says so.
   - **The rip.** Time left and the Dock's progress count the second reads (they reached zero with a whole second pass to go on a disc not in AccurateRip). Quit during a rip waits for the rip to stop and clean up. A disc pulled out mid-rip goes to the no-disc screen instead of an album that can't be ripped. The track list scrolls to the track being read.
   - **Smaller.** "Bin" sits in the middle of the title strip whatever is at its right. The wrong-drive text says what differs for another Apple SuperDrive (mechanism or firmware). The cover gives way when long names wrap, and the folder line stops at four lines. "Drop a cover" where there is none. Track titles are reachable by VoiceOver while they can be edited. Notification permission is asked at the first rip, not at launch (B10; still to be tried from /Applications). Errors read as sentences rather than as Swift values.
   - *Checked:* Return in a focused field still starts the rip (debug state, 2026-12-16). `swift test` (68) and a debug build pass; every screen looked at from debug states, including `looking-up`, `wrong-mechanism`, `-BinSuspects 2`, `-BinArtist`, `-BinDiscs`.
   - *Not checked:* everything above that needs a disc: the same disc coming back, re-ripping several tracks, a track with no file, quit and a pulled disc mid-rip, the time left on a disc not in AccurateRip, the list following a rip of more tracks than fit, a slow or offline lookup, a set without disc IDs. `scripts/release.sh` now asks again whether Bin is running just before replacing it and puts `site/` back if a deploy fails; neither path has been run.

   *Not checked:* Reduce Motion (left out, the user's call, 2026-12-12) and a real wrong drive (DR1), which needs another drive.
7. **Acceptance.** G1 to G10. *Where it stands, 2026-12-11:* G1 has one disc of ten (the first test disc, bit-identical); the second disc has no stock XLD rip to compare. G2 holds on both discs so far. G3 has a real SUSPECT (the second disc), though not from a known-damaged disc. G7 has cancel from the window and Ctrl-C from `bin`; force-quit and pulling the cable are not run. G4, G5, G6, G8, G9 and G10 are not run on the drive.

## Releases

Set up 2026-12-12, at the user's request, as Cue's (Cue PRD › Releases): an app installed from a notarized zip that updates itself through Sparkle from its own site.

- **Version and build.** The version is `Bin.version` in BinKit (`0.0.3` since 2026-12-16), the one the log and the `ENCODER` tag give, and `MARKETING_VERSION` must match it. The build number is the release's time (`YYYYMMDDHHMM`), as Cue's, so each release is newer than the last; development builds are `1`. Until then the app's bundle carried XLD's version strings (`20250302`, `r663 core, in Bin 0.0.1`), which Sparkle can't compare. Bin already rewrote the log's first line and the tag, so the only other place the build shows is the User-Agent of XLD's AccurateRip request, now `XLD/<build>`.
- **Signing.** Release builds sign with the team (F87BNUZAVJ) and the hardened runtime. `scripts/release.sh` archives, exports with Developer ID, notarizes with the family's `blit-notary` profile, staples, and zips. Debug builds are still signed to run locally only.
- **Updates.** Sparkle 2.10. The feed is `https://bin.floor1point2.com/appcast.xml`; updates are signed with the family's EdDSA key (Blit's, Sparkle's default Keychain account, which Cue's and Rune's are signed with too), whose public half is `SUPublicEDKey` in `Support/Info.plist`. Only a Release copy in /Applications runs the updater. It checks once a day; Bin › Check for Updates… checks now; Settings shows the version and turns the daily check off.
- **The site.** bin.floor1point2.com: one page, the feed and the current zip, in Bin's palette and type, with the approved "done, accurate" mockup as its picture (`site/`, described in `site/README.md`). Unlisted, because public distribution waits on the licensing review ([The ripping core](#the-ripping-core)): `noindex` on every response, `robots.txt` closed, not in floor1point2.com's `apps.json`. *Closed alpha* (the user, 2026-12-12, as Whiterose's page): the button is greyed out and says so, with "There's no download. If you're meant to have it, you already do, and it updates itself." There's no stable `Bin.zip`; only Sparkle's versioned zip is on the site, public to anyone who knows its name. Hosted on Cloudflare as the Worker `bin` serving `site/` as static assets (`wrangler.jsonc`; wrangler now makes a new Pages project this way), deployed from this Mac by `release.sh`, not from git. *Opened 2026-12-17 (the user), with the repository going public:* a Download button for `downloads/Bin.zip` (the current release under a stable name, which `release.sh` now writes beside Sparkle's), `noindex` and the closed `robots.txt` removed, a sitemap, a link preview, and the picture replaced by the 0.0.3 window itself (`site/README.md`). The share images are in `site/brand/`, drawn by `scripts/brand/bin-brand.html` (`scripts/make-brand.sh`).
- **Publishing.** `PUBLISH=1 NOTES="…" scripts/release.sh` needs a clean tree, checks that the Keychain's Sparkle key is the one in the app, builds, notarizes, signs the zip, writes `site/appcast.xml` and `site/downloads/`, deploys, and commits those two. `INSTALL=1` also replaces /Applications/Bin.app. It stops if the app links any library outside itself and macOS.

*Releases so far:*
- **0.0.1 (202612120643), 2026-12-12: failed at launch.** It loaded libFLAC from `/opt/homebrew`; the hardened runtime refuses a library signed by another team, so dyld stopped it ("Library not loaded … different Team IDs"). Only ever installed on this Mac; replaced the same day.
- **0.0.1 (202612120707), 2026-12-12.** libFLAC and libogg linked statically. BinKit's tests pass (63, including FLAC encode and decode). Notarized and accepted by Gatekeeper, installed in /Applications, opens (the user). The live feed and both zips were checked against the build, and the signature verifies with the family key.

- **0.0.2 (202612151741), 2026-12-15.** The details fields wrap long names (stage 6, 2026-12-15). Version raised so Sparkle offers a version a copy doesn't already have; the log's first line and the `ENCODER` tag now say 0.0.2. Notarized, installed, opens; feed, zip and signature checked live.
- **0.0.3 (202612161458), 2026-12-16.** The fixes from the review of 2026-12-16 (stage 6, and [The ripping core](#the-ripping-core)): when AccurateRip is asked, re-rip, sets, names, the lookup, the layout. BinKit's tests pass (68). Notarized and accepted by Gatekeeper; the live feed and zip are the build's, and the signature verifies with the family key. *Installed 2026-12-16*, by hand rather than by the script: Bin 0.0.2 was running from /Applications when the script got there (the new check, in its first use), so it left that copy alone; once the user had quit Bin, `build/release/Bin.app` was copied over it the way the script does. /Applications/Bin.app is 0.0.3 (202612161458), its signature verifies and Gatekeeper accepts it as notarized. Not opened since. Published before any of these changes had been through a rip, at the user's request.
*Not checked with the release build:* a rip. It is the first build under the hardened runtime, so the drive (IOKit and DiskArbitration), AccurateRip, MusicBrainz and the cover need one rip from /Applications. Notifications (B10): a Release build run from `build/release/` still logged "Notifications are not allowed for this application" on 2026-12-12; to be tried from /Applications.

## Open questions

1. **Track file names.** `NN. Title.flac`, and `NN. Artist - Title.flac` when track artists differ (the proposal, matching the newest albums in the library), or `NN - Artist - Title.flac` throughout (the most common form in the library, by 26 albums)?
2. **Default rip location.** `~/Music/Bin`, or somewhere else on this Mac?
3. **Which year goes in the folder name** for a reissue or remaster: the album's first release (the proposal), or this edition's? The library has both (`The Beatles (White Album) [Super Deluxe] (1968)`, `Black Sabbath (2012) [SHM-SACD]`).
4. **A colon in a title** ("Live: Right Here, Right Now"). macOS can't store it in a name as the user sees it. Replace it with " -", or drop it? *Measured 2026-12-11 (OUT12):* the library drops it in 46 of 100 cases and uses "- " in 16; Bin drops it. Confirm, or pick "- ".
5. **Embed the cover in each FLAC** as well as writing `Cover.jpg`? Embedding survives a file leaving its folder; it also puts a copy in every track.
6. **Hidden audio before track 1** (RP9): save as `00. Title.flac`, or only report it?
7. **Pre-emphasis.** A few 1980s discs are mastered with it and sound bright unless de-emphasized on playback. Bin records the flag (RP10). Does Cue act on it, and should it?
8. **Marking a suspect rip** (OUT9): `[SUSPECT]` on the folder name, or only in the log and the window?
9. **Volume leveling.** Cue has its own (Cue PRD, 2026-10-15). Does it want ReplayGain or R128 tags from Bin, or does it measure for itself?
10. **Other metadata sources.** If MusicBrainz misses too many of the user's discs in V7, add Discogs (XLD has the code) or GnuDB?
11. **CUETools Database.** A second verification database that can also repair some errors. XLD has no support for it, so it would be new code. Worth it after the first release?
12. **cd.banast.as.** Should a finished rip tell the CD catalog site that the disc has been ripped, and how well?
13. **A rip history.** A list of what Bin has ripped and each album's outcome, or is the folder and its log enough?
14. **More than one Mac.** Will the SuperDrive only ever be used on this Mac? *2026-12-12:* the release process exists now ([Releases](#releases)), so another Mac can install and update Bin. The drive lock (DR1) still ties ripping to this one drive.

### Decided

- **The name is Bin** (the user, 2026-12-11).
- **Built on XLD's ripping core, with a new app around it,** not a reskin of XLD and not a rewrite (2026-12-11).
- **Swift for the new code, the existing C and Objective-C for the core; not Rust** (2026-12-11).
- **One drive, calibrated and locked** (the user, 2026-12-11).
- **FLAC only** (the user, 2026-12-11).
- **The rip location is a setting; Bin doesn't rip straight to the library** (the user, 2026-12-11).
- **Organization follows the existing library; design follows Cue** (the user, 2026-12-11).
- **The repository is private, under floor1point2** (2026-12-11). *2026-12-17:* prepared for going public as open source (the user): README rewritten, `THIRD_PARTY.md` added, the tree and history checked for secrets (none). Bin's own code is GPL 2 or later (`LICENSE`), the license of the cdparanoia file already compiled in and the likeliest reading of XLD's; it can be changed if tmkk says otherwise, since all of it is the user's.
- **Releases as Cue's: Developer ID, notarized, Sparkle updates signed with the family key, from bin.floor1point2.com** (the user, 2026-12-12). The site is unlisted until the licensing review.
