// bin: Bin's command-line tool (PRD T2), over BinKit. No app UI yet.
//
// The rip sequence is in BinRip; naming rules in BinNaming; MusicBrainz,
// the cover and tags in BinMetadata. Reading, re-reading, checksums and
// AccurateRip are XLD r663's, through BinXLD.

import Foundation
import XLDCore
import BinRip
import BinNaming
import BinMetadata

setvbuf(stdout, nil, _IOLBF, 0)

struct CLIError: Error, CustomStringConvertible {
    let description: String
    init(_ d: String) { description = d }
}

func eprint(_ s: String) {
    FileHandle.standardError.write((s + "\n").data(using: .utf8)!)
}

// MARK: - Arguments

struct Args {
    var command = ""
    var positional: [String] = []
    var options: [String: [String]] = [:]
    var flags: Set<String> = []

    static let valued: Set<String> = [
        "--offset", "--out", "--device", "--retries", "--tracks", "--release", "--track",
        "--artist", "--album", "--edition", "--year", "--date", "--genre", "--title", "--track-artist",
    ]

    init(_ argv: [String]) throws {
        var it = argv.dropFirst().makeIterator()
        guard let cmd = it.next() else { throw CLIError(Args.usage) }
        command = cmd
        while let a = it.next() {
            if Args.valued.contains(a) {
                guard let v = it.next() else { throw CLIError("\(a) needs a value") }
                options[a, default: []].append(v)
            } else if a.hasPrefix("--") {
                flags.insert(a)
            } else {
                positional.append(a)
            }
        }
    }

    func value(_ k: String) -> String? { options[k]?.last }
    func has(_ f: String) -> Bool { flags.contains(f) }

    static let usage = """
    usage:
      bin rip [--out <folder>] [--release <mbid>] [--offline] [--no-eject]
              [--keep-both | --replace] [--no-accuraterip] [--tracks 1,2,...]
              [--artist <a>] [--album <a>] [--edition <e>] [--year <yyyy>] [--date <d>]
              [--genre <g>] [--title N=<title>]... [--track-artist N=<artist>]...
      bin rerip <album or disc folder> --track <n> [--no-eject]
      bin lookup [--release <mbid>] [--offline]     what a rip would be named, without ripping
      bin drive [--cache]                           the drive, its lock, and (--cache) XLD's cache test
      bin config [rip-location <folder>] [eject on|off]
      bin unfinished [--out <folder>] [--remove]    rips left by a cancel or crash
    """
}

// MARK: - Output

final class Console: RipReporter {
    var lastShown = -1
    func say(_ line: String) { print(line) }
    func progress(track: Int, pass: String, fraction: Double) {
        let pct = Int(fraction * 100)
        if pct == lastShown { return }
        lastShown = pct
        FileHandle.standardError.write(String(format: "\rTrack %02d  %@  %3d%%", track, pass, pct).data(using: .utf8)!)
    }
    func endProgress() {
        if lastShown >= 0 { FileHandle.standardError.write("\r\u{1B}[K".data(using: .utf8)!) }
        lastShown = -1
    }
}

// MARK: - The disc and its metadata

func resolveDevice(_ args: Args) throws -> String {
    if let d = args.value("--device") { return d }
    let found = SystemDrive.cdMediaDevices()
    guard let first = found.first else { throw CLIError("No audio CD found. Insert a disc in the SuperDrive.") }
    if found.count > 1 { throw CLIError("More than one disc found (\(found.joined(separator: ", "))); pass --device.") }
    return first
}

func printTOC(_ disc: OpenDisc) {
    print("     Track |   Start  |  Length  |   Gap    | Start sector | Notes")
    for t in disc.tracks {
        var notes: [String] = [t.isAudio ? "audio" : "data"]
        if t.preEmphasis { notes.append("pre-emphasis") }
        if let i = t.isrc { notes.append("ISRC \(i)") }
        print(String(format: "      %3d  | %@ | %@ | %@ |   %7lld    | %@", t.number, TimeFormat.msf(t.index),
                     TimeFormat.msf(t.frames), TimeFormat.msf(t.gap), t.index / 588, notes.joined(separator: ", ")))
    }
    if let m = disc.xld.mcn { print("MCN: \(m)") }
}

/// MD1-MD3: MusicBrainz by disc ID, a choice when several releases match,
/// CD-Text or blank fields when none (or offline).
func lookUpMetadata(_ disc: OpenDisc, _ args: Args) throws -> AlbumMetadata {
    let discID = disc.musicBrainzDiscID
    let trackCount = disc.audioTracks.count
    print("MusicBrainz disc ID: \(discID)")
    if args.has("--offline") {
        print("Offline: no lookup; CD-Text or blank fields.")
        return disc.cdText
    }
    let mb = MusicBrainzClient()
    var releaseID = args.value("--release")
    if releaseID == nil {
        let candidates: [ReleaseCandidate]
        do { candidates = try mb.releases(discID: discID, toc: disc.toc) }
        catch {
            print("MusicBrainz didn't answer (\(error)); using CD-Text or blank fields.")
            return disc.cdText
        }
        switch candidates.count {
        case 0:
            print("MusicBrainz has no release with this disc." + (disc.cdText.source == .cdText ? " Using the disc's CD-Text." : " Fields are blank; fill them with --artist, --album, --title N=..."))
            return disc.cdText
        case 1:
            releaseID = candidates[0].id
            print("Release: \(candidates[0].summary)")
        default:
            print("\(candidates.count) releases match this disc:")
            for (i, c) in candidates.enumerated() { print(String(format: "  %2d. ", i + 1) + c.summary + "  [\(c.id)]") }
            if isatty(STDIN_FILENO) == 1 {
                FileHandle.standardOutput.write("Which one? (number; the barcode on the case settles it) ".data(using: .utf8)!)
                guard let line = readLine(), let n = Int(line.trimmingCharacters(in: .whitespaces)), n >= 1, n <= candidates.count else {
                    throw CLIError("No release chosen.")
                }
                releaseID = candidates[n - 1].id
            } else {
                throw CLIError("Several releases match; pass --release <mbid> with one of the IDs above.")
            }
        }
    }
    var album = try mb.album(releaseID: releaseID!, discID: discID, trackCount: trackCount, toc: disc.toc)
    if album.tracks.count != trackCount {
        print("Note: the release lists \(album.tracks.count) tracks on this disc; the disc has \(trackCount).")
    }
    album.discID = discID
    return album
}

/// MD4: field overrides.
func applyOverrides(_ a: inout AlbumMetadata, _ args: Args) throws {
    if let v = args.value("--artist") { a.albumArtist = v; a.albumArtistForFolder = v }
    if let v = args.value("--album") { a.album = v }
    if let v = args.value("--edition") { a.edition = v }
    if let v = args.value("--year") { a.originalYear = v }
    if let v = args.value("--date") { a.date = v }
    if let v = args.value("--genre") { a.genre = v }
    func pairs(_ key: String) throws -> [(Int, String)] {
        try (args.options[key] ?? []).map { s in
            guard let eq = s.firstIndex(of: "="), let n = Int(s[..<eq]) else { throw CLIError("\(key) takes N=value, got \(s)") }
            return (n, String(s[s.index(after: eq)...]))
        }
    }
    for (n, v) in try pairs("--title") {
        if let i = a.tracks.firstIndex(where: { $0.number == n }) { a.tracks[i].title = v }
        else { a.tracks.append(TrackMetadata(number: n, title: v, artist: a.albumArtist)) }
    }
    for (n, v) in try pairs("--track-artist") {
        if let i = a.tracks.firstIndex(where: { $0.number == n }) { a.tracks[i].artist = v }
        else { a.tracks.append(TrackMetadata(number: n, title: "", artist: v)) }
    }
    // A track with no artist of its own takes the album artist.
    for i in a.tracks.indices where a.tracks[i].artist.isEmpty { a.tracks[i].artist = a.albumArtist }
}

func albumFolderName(_ a: AlbumMetadata) -> String { AlbumNames.folder(a) }

func printPlan(_ a: AlbumMetadata, _ disc: OpenDisc) {
    let folder = albumFolderName(a)
    let audio = disc.audioTracks
    let differ = Naming.trackArtistsDiffer(audio.map { a.track(Int($0.number))?.artist ?? a.albumArtist })
    print("\nAlbum folder: \(folder)" + (a.discTotal > 1 ? "/\(Naming.discFolder(a.discNumber))" : ""))
    for t in audio {
        let n = Int(t.number)
        let tm = a.track(n)
        print("  " + Naming.fileSystemName(Naming.trackFile(number: n, trackCount: audio.count, title: tm?.title ?? "",
                                                            artist: differ ? tm?.artist : nil)))
    }
    var facts = ["source \(a.source.rawValue)"]
    if !a.date.isEmpty { facts.append("date \(a.date)") }
    if !a.originalDate.isEmpty { facts.append("first released \(a.originalDate)") }
    if !a.genre.isEmpty { facts.append("genre \(a.genre)") }
    if !a.label.isEmpty { facts.append("label \(a.label)") }
    if !a.catalogNumber.isEmpty { facts.append("cat. \(a.catalogNumber)") }
    if !a.barcode.isEmpty { facts.append("barcode \(a.barcode)") }
    if a.discTotal > 1 { facts.append("disc \(a.discNumber) of \(a.discTotal)") }
    if a.isCompilation { facts.append("compilation") }
    print("  (" + facts.joined(separator: " · ") + ")")
}

// MARK: - Cancel (RP15)

func installCancelHandler() {
    signal(SIGINT) { _ in
        if BinXLDCancelRequested() { _exit(130) }   // a second Ctrl-C quits at once
        BinXLDRequestCancel()
        let msg = "\nCancelling at the next block...\n"
        _ = msg.withCString { write(STDERR_FILENO, $0, strlen($0)) }
    }
}

// MARK: - Commands

func ripLocation(_ args: Args, _ config: Config) throws -> URL {
    try RipLocation.check(args.value("--out") ?? config.effectiveRipLocation)
}

func ripCommand(_ args: Args) throws -> Int32 {
    let config = Config.load()
    let root = try ripLocation(args, config)
    let eject = config.effectiveEject && !args.has("--no-eject")
    var options = RipOptions()
    options.useAccurateRip = !args.has("--no-accuraterip") && !args.has("--offline")
    // Hidden overrides, for testing only (DR2 has no preferences).
    if let o = args.value("--offset") { guard let v = Int32(o) else { throw CLIError("--offset takes a number") }; options.readOffset = v }
    if let r = args.value("--retries") { guard let v = Int32(r) else { throw CLIError("--retries takes a number") }; options.retryCount = v }
    if let list = args.value("--tracks") { options.tracks = Set(list.split(separator: ",").compactMap { Int($0) }) }

    let unfinished = WorkingFolder.unfinished(in: root)
    if !unfinished.isEmpty {
        print("Note: \(unfinished.count) unfinished rip\(unfinished.count == 1 ? "" : "s") in \(root.path) (`bin unfinished` lists them).")
    }

    let device = try resolveDevice(args)
    let disc = try OpenDisc(device: device)
    var ejectAtEnd = false
    defer { disc.close(eject: ejectAtEnd) }
    print("Used drive : \(disc.enclosure.map(\.description) ?? "?") · mechanism \(disc.mechanism)")
    print("Media type : \(disc.xld.mediaType)\nDevice     : \(device)\n")
    printTOC(disc)

    // OUT2.
    let needed = disc.xld.totalFrames * 4
    if let short = RipLocation.shortfall(at: root, needed: needed) {
        throw CLIError(String(format: "Not enough room in %@: the disc needs %.0f MB uncompressed; free %.0f MB more.", root.path, Double(needed) / 1e6, Double(short) / 1e6))
    }

    var album = try lookUpMetadata(disc, args)
    try applyOverrides(&album, args)
    printPlan(album, disc)

    var cover: CoverArt.Result?
    if let id = album.releaseID {
        do {
            cover = try CoverArt.front(releaseID: id)
            print(cover.map { "Cover: \($0.width)×\($0.height)\($0.resized ? " (scaled down to 3,000 px)" : "")" } ?? "No cover in the Cover Art Archive; ripping without one.")
        } catch {
            print("Cover Art Archive didn't answer (\(error)); ripping without a cover.")
        }
    }

    let choice: ExistingAlbumChoice = args.has("--replace") ? .replace : args.has("--keep-both") ? .keepBoth : .ask
    let placement = try Placement.plan(root: root, albumFolderName: albumFolderName(album),
                                       disc: album.discNumber, discTotal: album.discTotal, choice: choice)
    if let e = placement.existingAlbumFolder { print("Adding \(placement.discFolderName ?? "") to \(e.lastPathComponent)") }
    if let r = placement.replacing { print("Will move \(r.lastPathComponent) to the Trash when the rip is in place.") }
    print("")

    installCancelHandler()
    let awake = StayAwake(reason: "Bin is ripping a CD")
    defer { awake.release() }
    let console = Console()
    let started = Date()
    let report = try Ripper(disc: disc, reporter: console).rip(album: album, placement: placement, cover: cover, options: options)
    if report.cancelled { return 130 }

    print("\nOutcome:")
    for t in report.tracks {
        let mark = t.verdict.outcome == .accurate ? "✓" : t.verdict.outcome == .consistent ? "○" : "✕"
        let why = t.verdict.outcome == .accurate ? t.accurateRipText : t.verdict.reasons.joined(separator: "; ")
        print(String(format: "  %@ %02d %@  %@", mark, t.number, t.verdict.outcome.description.padding(toLength: 10, withPad: " ", startingAt: 0), why))
    }
    print("Album: \(report.album)")
    print("Ripped to: \(report.discFolder?.path ?? "?")")
    print("Took \(Int(Date().timeIntervalSince(started))) s")
    ejectAtEnd = eject
    return report.album == .suspect ? 1 : 0
}

func reripCommand(_ args: Args) throws -> Int32 {
    guard let folderArg = args.positional.first else { throw CLIError("bin rerip <album or disc folder> --track <n>") }
    guard let ts = args.value("--track"), let n = Int(ts) else { throw CLIError("--track <n> is required") }
    var folder = URL(fileURLWithPath: (folderArg as NSString).expandingTildeInPath).standardizedFileURL
    _ = try RipLocation.check(folder.deletingLastPathComponent().path)
    let config = Config.load()
    let device = try resolveDevice(args)
    let disc = try OpenDisc(device: device)
    var ejectAtEnd = false
    defer { disc.close(eject: ejectAtEnd) }
    // An album folder with Disc N folders: pick the one ripped from this disc.
    let fm = FileManager.default
    let subs = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { Naming.isDiscFolder($0.lastPathComponent) }
        .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    if !subs.isEmpty {
        let id = disc.accurateRipID.string
        guard let match = subs.first(where: { d in AlbumState.logs(in: d).contains { (try? String(contentsOf: $0, encoding: .utf8))?.contains("AccurateRip disc ID : \(id)") == true } }) else {
            throw CLIError("None of the discs in \(folder.lastPathComponent) was ripped from the disc in the drive.")
        }
        folder = match
    }
    var options = RipOptions()
    options.useAccurateRip = !args.has("--no-accuraterip")
    if let o = args.value("--offset"), let v = Int32(o) { options.readOffset = v }
    installCancelHandler()
    let awake = StayAwake(reason: "Bin is ripping a CD")
    defer { awake.release() }
    // A track whose first read failed has no file to take its tags from: the release named in the log gives them.
    var album: AlbumMetadata?
    let prefix = String(format: disc.audioTracks.count >= 100 ? "%03d. " : "%02d. ", n)
    let hasFile = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
        .contains { $0.pathExtension == "flac" && $0.lastPathComponent.hasPrefix(prefix) }
    if !hasFile, let log = AlbumState.logs(in: folder).first, let text = try? String(contentsOf: log, encoding: .utf8),
       let line = text.components(separatedBy: "\n").first(where: { $0.contains("Metadata: MusicBrainz release ") }),
       let id = line.components(separatedBy: "MusicBrainz release ").last?.trimmingCharacters(in: .whitespaces), !id.isEmpty {
        print("Track \(n) wasn't written the first time; its name and tags come from MusicBrainz release \(id).")
        album = try? MusicBrainzClient().album(releaseID: id, discID: disc.musicBrainzDiscID, trackCount: disc.audioTracks.count, toc: disc.toc)
        album?.discID = disc.musicBrainzDiscID
    }
    let console = Console()   // held here: the ripper's was once its only owner, and a weak one
    let r = try Ripper(disc: disc, reporter: console).rerip(discFolder: folder, track: n, album: album, options: options)
    print("Track \(n): earlier \(r.old?.description ?? "unknown"), this read \(r.new.outcome)" +
          (r.new.reasons.isEmpty ? "" : " (\(r.new.reasons.joined(separator: "; ")))"))
    print(r.replaced ? "The new rip replaced the earlier one (moved to the Trash)." : "The earlier rip is as good or better; kept it.")
    print("Album folder: \(r.albumFolder.path)")
    ejectAtEnd = config.effectiveEject && !args.has("--no-eject")
    return r.new.outcome == .suspect && !r.replaced ? 1 : 0
}

func lookupCommand(_ args: Args) throws -> Int32 {
    let device = try resolveDevice(args)
    let disc = try OpenDisc(device: device, readSubchannel: false)
    defer { disc.close(eject: false) }
    print("AccurateRip disc ID: \(disc.accurateRipID.string)")
    var album = try lookUpMetadata(disc, args)
    try applyOverrides(&album, args)
    printPlan(album, disc)
    if let id = album.releaseID {
        let cover = try? CoverArt.front(releaseID: id)
        print(cover.map { "Cover: \($0.width)×\($0.height)\($0.resized ? ", would be scaled down" : "")" } ?? "No cover found")
    }
    return 0
}

func driveCommand(_ args: Args) throws -> Int32 {
    let device = try resolveDevice(args)
    let enclosure = SystemDrive.enclosureIdentity(device: device)
    try SystemDrive.unmount(device)
    let xld: BinXLDDisc
    do { xld = try BinXLDDisc(device: device) } catch { SystemDrive.remount(device); throw error }
    defer { xld.close(); SystemDrive.remount(device) }
    let mechanism = DriveIdentity(vendor: xld.vendor, product: xld.product, revision: xld.revision)
    print("Device     : \(device)")
    print("Enclosure  : \(enclosure.map(\.description) ?? "(no name from macOS)")")
    print("Mechanism  : \(mechanism)")
    print("Media type : \(xld.mediaType)")
    print("Lock       : " + (DriveLock.refusal(enclosure: enclosure, mechanism: mechanism) == nil ? "the calibrated drive" : "NOT the calibrated drive"))
    print("Constants  : offset \(DriveConstants.readOffset > 0 ? "+" : "")\(DriveConstants.readOffset), \(DriveConstants.ripperMode), C2 \(DriveConstants.useC2Pointers ? "on" : "off"), \(DriveConstants.retryCount) retries, read speed \(DriveConstants.readSpeed)")
    let tracks = xld.readTracks(withSubchannel: false)
    print("Disc       : \(tracks.count) tracks, \(TimeFormat.msf(xld.totalFrames))")
    guard args.has("--cache") else { return 0 }
    xld.close()
    print("\nXLD drive cache analysis (reads the disc for about five minutes)...")
    let started = Date()
    let a = BinXLDDisc.analyzeCache(forDevice: device)
    print("Return code             : \(a.returnCode)")
    print("Cache size              : \(a.cacheSectors) sectors (\(a.cacheSectors * 2352 / 1024) KB)")
    print("Backseek flushes cache  : \(a.backseekFlushCapable == 1 ? "yes" : a.backseekFlushCapable == 0 ? "no" : "unknown")")
    print("Took                    : \(Int(Date().timeIntervalSince(started))) s\n\n" + a.summary)
    return 0
}

func configCommand(_ args: Args) throws -> Int32 {
    var c = Config.load()
    var p = args.positional.makeIterator()
    while let key = p.next() {
        guard let v = p.next() else { throw CLIError("\(key) needs a value") }
        switch key {
        case "rip-location": c.ripLocation = try RipLocation.check(v).path
        case "eject": c.ejectWhenDone = (v == "on" || v == "yes" || v == "true")
        default: throw CLIError("Unknown setting \(key). Settings: rip-location, eject")
        }
        try c.save()
    }
    print("rip-location : \(c.effectiveRipLocation)\(c.ripLocation == nil ? " (default)" : "")")
    print("eject        : \(c.effectiveEject ? "on" : "off")")
    print("(stored in \(Config.defaultFile.path))")
    return 0
}

func unfinishedCommand(_ args: Args) throws -> Int32 {
    let root = try ripLocation(args, Config.load())
    let list = WorkingFolder.unfinished(in: root)
    if list.isEmpty { print("No unfinished rips in \(root.path)."); return 0 }
    for u in list {
        print(u.path)
        if args.has("--remove") { try FileManager.default.trashItem(at: u, resultingItemURL: nil); print("  moved to the Trash") }
    }
    if !args.has("--remove") { print("Resuming isn't built yet; `bin unfinished --remove` moves these to the Trash.") }
    return 0
}

do {
    let args = try Args(CommandLine.arguments)
    let status: Int32
    switch args.command {
    case "rip": status = try ripCommand(args)
    case "rerip": status = try reripCommand(args)
    case "lookup": status = try lookupCommand(args)
    case "drive": status = try driveCommand(args)
    case "config": status = try configCommand(args)
    case "unfinished": status = try unfinishedCommand(args)
    default: throw CLIError(Args.usage)
    }
    exit(status)
} catch {
    eprint("bin: \(error)")
    exit(2)
}
