// The rip sequence (PRD stage 3): new code whose order follows XLD r663's
// XLDController -beginDecode: and XLDConverterTask -convert. Reading,
// re-reading, checksums and AccurateRip are XLD's, through BinXLD.

import Foundation
import XLDCore
import BinFLAC
import BinNaming
import BinMetadata

public protocol RipReporter: AnyObject {
    func say(_ line: String)
    func progress(track: Int, pass: String, fraction: Double)
    func endProgress()
    /// After each block XLD reads: where the read is and what it met (the
    /// app's cells and telemetry, B6, B7). By default, `progress`.
    func read(_ progress: ReadProgress)
    /// After each pass over a track: XLD's result so far. A track's
    /// outcome is final only in the report (RP4: AccurateRip's answer can
    /// change until every track is read). By default, nothing.
    func trackRead(_ result: TrackReadResult)
}

public enum ReadPass: String, Sendable {
    case copy = "copy"
    case secondRead = "second read"
}

/// One block's worth of progress (BinXLDReadProgress), for one pass.
public struct ReadProgress: Sendable {
    public var track: Int
    public var pass: ReadPass
    /// Samples read so far and to read, in this pass over the track.
    public var done: Int64
    public var total: Int64
    /// Sectors re-read or corrected, and given up on or left inconsistent,
    /// so far in this pass (XLD's counts).
    public var reReads: Int
    public var failures: Int
    public var fraction: Double { total > 0 ? Double(done) / Double(total) : 0 }
    public init(track: Int, pass: ReadPass, done: Int64, total: Int64, reReads: Int, failures: Int) {
        self.track = track; self.pass = pass; self.done = done; self.total = total
        self.reReads = reReads; self.failures = failures
    }
}

public struct TrackReadResult: Sendable {
    public var track: Int
    public var pass: ReadPass
    public var facts: TrackFacts
    public var accurateRipText: String
}

public extension RipReporter {
    func read(_ p: ReadProgress) { progress(track: p.track, pass: p.pass.rawValue, fraction: p.fraction) }
    func trackRead(_ result: TrackReadResult) {}
}

public struct RipOptions: Sendable {
    public var useAccurateRip = true
    /// Only these tracks (testing); nil for the whole disc.
    public var tracks: Set<Int>?
    public var readOffset = DriveConstants.readOffset
    public var retryCount = DriveConstants.retryCount
    public init() {}
}

public struct TrackReport: Sendable {
    public var number: Int
    public var fileName: String
    public var facts: TrackFacts
    public var verdict: Verdict
    public var accurateRipText: String
    public init(number: Int, fileName: String, facts: TrackFacts, verdict: Verdict, accurateRipText: String) {
        self.number = number; self.fileName = fileName; self.facts = facts; self.verdict = verdict; self.accurateRipText = accurateRipText
    }
}

public struct RipReport: Sendable {
    public var albumFolder: URL?
    public var discFolder: URL?
    public var workingFolder: URL?
    public var tracks: [TrackReport] = []
    public var album: Outcome = .suspect
    public var cancelled = false
    public var notes: [String] = []
    public init() {}
}

enum FLACFile {
    static func writeTags(_ path: String, _ comments: [String]) throws {
        var cStrings = comments.map { strdup($0) }
        defer { cStrings.forEach { free($0) } }
        let status = cStrings.withUnsafeMutableBufferPointer { buf -> Int32 in
            buf.baseAddress!.withMemoryRebound(to: UnsafePointer<CChar>?.self, capacity: buf.count) {
                bin_flac_write_tags(path, $0, Int32(buf.count))
            }
        }
        if status != 0 { throw RipError("Couldn't write tags to \((path as NSString).lastPathComponent) (libFLAC status \(status)).") }
    }

    static func readTags(_ path: String) -> [String] {
        guard let p = bin_flac_read_tags(path) else { return [] }
        defer { free(p) }
        return String(cString: p).split(separator: "\n").map(String.init)
    }

    /// RP13: the CRC of the audio the closed file decodes to, nil if it
    /// doesn't decode cleanly (including libFLAC's MD5 check).
    static func decodedCRC(_ path: String) -> UInt32? {
        let r = bin_flac_decode(path)
        return (r.ok == 1 && r.md5_ok == 1) ? r.crc32 : nil
    }
}

public final class Ripper {
    let disc: OpenDisc
    /// Held for as long as the ripper: a reporter made in the call (`Ripper(disc:reporter: Console())`) has no
    /// other owner.
    let reporter: RipReporter?

    public init(disc: OpenDisc, reporter: RipReporter) {
        self.disc = disc
        self.reporter = reporter
    }

    func say(_ s: String) { reporter?.say(s) }

    /// XLDController -beginDecode:, extraction mode 3 (or 0 with HTOA):
    /// each track's following gap is appended to it.
    public static func span(of i: Int, in tracks: [BinXLDTrack], includeHTOA: Bool) -> (index: Int64, length: Int64) {
        let t = tracks[i]
        var index = t.index
        var length = t.frames
        if includeHTOA && i == 0 && t.gap != 0 {
            length = t.index + t.frames
            index = 0
        }
        if i < tracks.count - 1 { length += tracks[i + 1].gap }
        return (index, length)
    }

    static func accurateRipText(_ r: BinXLDTrackResult) -> String {
        switch r.accurateRipStatus {
        case 0: return "AccurateRip not checked"
        case 1: return "not in AccurateRip"
        case 2, 3: return "AccurateRip v1, confidence \(r.accurateRipV1Confidence)/\(r.accurateRipTotalSubmissions)" + (r.accurateRipStatus == 3 ? ", another pressing" : "")
        case 5, 6: return "AccurateRip v2, confidence \(r.accurateRipV2Confidence)/\(r.accurateRipTotalSubmissions)" + (r.accurateRipStatus == 6 ? ", another pressing" : "")
        case 7, 8: return "AccurateRip v1+v2, confidence \(r.accurateRipV1Confidence)+\(r.accurateRipV2Confidence)/\(r.accurateRipTotalSubmissions)" + (r.accurateRipStatus == 8 ? ", another pressing" : "")
        case 4: return "AccurateRip mismatch (\(r.accurateRipTotalSubmissions) submissions)"
        default: return r.accurateRipStatusName
        }
    }

    static func facts(_ r: BinXLDTrackResult, decoded: UInt32?, secondPass: Bool) -> TrackFacts {
        var f = TrackFacts()
        f.accurateRipSettled = r.accurateRipSettled
        f.accurateRipStatus = r.accurateRipStatus
        f.accurateRipSubmissions = r.accurateRipTotalSubmissions
        f.accurateRipConfidence = max(r.accurateRipV1Confidence, r.accurateRipV2Confidence)
        f.crc32 = r.crc32
        f.testCRC32 = secondPass ? r.crc32Test : nil
        f.readErrors = r.readErrors
        f.skipped = r.skipped
        f.inconsistency = r.inconsistency
        f.decodedCRC32 = decoded
        return f
    }

    /// A track's file name on disk (OUT6, OUT12), as the rip and a re-rip of a track with no file both make it.
    static func trackFileName(album: AlbumMetadata, audioNumbers: [Int], track n: Int) -> String {
        let differ = Naming.trackArtistsDiffer(audioNumbers.map { album.track($0)?.artist ?? album.albumArtist })
        let t = album.track(n)
        return Naming.fileSystemName(Naming.trackFile(number: n, trackCount: audioNumbers.count, title: t?.title ?? "",
                                                      artist: differ ? (t?.artist ?? "") : nil))
    }

    /// The sample after a track's last, when the next track is audio: where its post-track samples are read
    /// from if the next track's own read didn't supply them.
    func postTrackIndex(of i: Int) -> Int64? {
        let tracks = disc.tracks
        guard i + 1 < tracks.count, tracks[i + 1].isAudio else { return nil }
        let (index, length) = Ripper.span(of: i, in: tracks, includeHTOA: DriveConstants.includeHiddenTrackOneAudio)
        return index + length
    }

    /// Loads AccurateRip (RP2). Returns a line for the log.
    func loadAccurateRip(_ use: Bool) -> String {
        guard use else { return "AccurateRip: not checked (--no-accuraterip)" }
        let id = disc.accurateRipID
        let state = disc.xld.loadAccurateRip(from: id.url, timeout: DriveConstants.accurateRipTimeout)
        let words = ["network error; every track gets a second read", "no answer; every track gets a second read",
                     "disc found", "disc not in the database; every track gets a second read"]
        return "AccurateRip (\(id.string)): " + (state >= 0 && state < 4 ? words[Int(state)] : "state \(state)")
    }

    /// RP9: whether the pregap before track 1 holds audio. Reported, not saved.
    func hiddenTrackOneAudio() -> String? {
        guard let first = disc.tracks.first, first.isAudio, first.index > 0 else { return nil }
        let peak = disc.xld.peakOfSamples(from: 0, length: first.index)
        let len = TimeFormat.msf(first.index)
        if peak < 0 { return "Audio before track 1 (\(len)): could not be read to check it." }
        if peak == 0 { return "Audio before track 1 (\(len)): silence; not saved." }
        return "Audio before track 1 (\(len)): not silence (peak \(peak) of 32767). Not saved (PRD RP9, open question 6); rip it with XLD if it's wanted."
    }

    /// Facts about the disc for the log (RP10, RP11).
    func discNotes() -> [String] {
        var notes: [String] = []
        if let mcn = disc.xld.mcn { notes.append("Media catalog number \(mcn)") }
        for t in disc.tracks where !t.isAudio {
            notes.append("Track \(t.number) is a data track; not ripped")
        }
        for t in disc.tracks where t.isAudio && t.preEmphasis {
            notes.append("Track \(t.number) has pre-emphasis: recorded in the cue sheet and the PRE_EMPHASIS tag, audio not de-emphasized")
        }
        let isrcs = disc.tracks.filter { $0.isrc != nil }.count
        if isrcs > 0 { notes.append("ISRCs read for \(isrcs) of \(disc.audioTracks.count) tracks") }
        return notes
    }

    // MARK: - The whole disc

    public func rip(album: AlbumMetadata, placement: Placement, cover: CoverArt.Result?, options: RipOptions) throws -> RipReport {
        var report = RipReport()
        let tracks = disc.tracks
        let audio = disc.audioTracks
        let wanted = options.tracks ?? Set(audio.map { Int($0.number) })
        let trackTotal = audio.count

        // Names (OUT3, OUT6, OUT8).
        let audioNumbers = audio.map { Int($0.number) }
        func fileName(_ n: Int) -> String { Ripper.trackFileName(album: album, audioNumbers: audioNumbers, track: n) }
        let folderArtist = album.albumArtistForFolder.isEmpty ? album.albumArtist : album.albumArtistForFolder
        // Room left for ".cue" and ".log" (a name of 255 bytes with the extension added failed after the rip).
        let sidecar = Naming.fileSystemName(Naming.sidecarBase(artist: folderArtist, album: album.album,
                                                               disc: album.discTotal > 1 ? album.discNumber : nil),
                                            maxBytes: Naming.sidecarMaxBytes)

        let work = try WorkingFolder(placement: placement)
        report.workingFolder = work.url
        let discDir = work.discURL
        say("Working folder: \(work.url.path)")

        say(loadAccurateRip(options.useAccurateRip))
        disc.xld.prepareRip(withOffset: options.readOffset, retryCount: options.retryCount,
                            checkInconsistency: true, trustARResult: true,
                            includeHTOA: DriveConstants.includeHiddenTrackOneAudio,
                            cueFileName: sidecar + ".cue",
                            title: album.album.isEmpty ? Naming.unknownAlbum : album.album,
                            artist: album.albumArtist)
        // XLD metadata, for XLD's cue sheet writer.
        for t in tracks {
            let n = Int(t.number)
            var md: [String: Any] = [:]
            if let tm = album.track(n) {
                if !tm.title.isEmpty { md[BinXLDKeyTitle] = tm.title }
                if !tm.artist.isEmpty { md[BinXLDKeyArtist] = tm.artist }
            }
            if !album.album.isEmpty { md[BinXLDKeyAlbum] = album.album }
            if !album.albumArtist.isEmpty { md[BinXLDKeyAlbumArtist] = album.albumArtist }
            if !album.genre.isEmpty { md[BinXLDKeyGenre] = album.genre }
            let date = album.date.isEmpty ? album.originalYear : album.date
            if !date.isEmpty { md[BinXLDKeyDate] = date }
            if album.discTotal > 1 {
                md[BinXLDKeyDisc] = NSNumber(value: album.discNumber)
                md[BinXLDKeyTotalDiscs] = NSNumber(value: album.discTotal)
            }
            if album.isCompilation { md[BinXLDKeyCompilation] = NSNumber(value: true) }
            disc.xld.setMetadata(md, forTrack: Int32(n))
        }
        say("Ripper mode: \(DriveConstants.ripperMode) · offset \(options.readOffset > 0 ? "+" : "")\(options.readOffset) · max retries \(options.retryCount) · C2 \(DriveConstants.useC2Pointers ? "on" : "off") · gaps appended (except HTOA)")

        report.notes = discNotes()
        if let h = hiddenTrackOneAudio() { report.notes.append(h); say(h) }
        for n in report.notes where !n.hasPrefix("Audio before") { say(n) }

        // First pass: the copy (RP1, RP12, RP13).
        var facts: [Int: TrackFacts] = [:]
        var names: [Int: String] = [:]
        var arText: [Int: String] = [:]
        // AccurateRip's answer for a track is asked for once, and only when the samples after it have been
        // read: XLD's validator settles it the first time it is asked, and a match at another pressing's offset
        // needs the next track's first 2,352 samples, which arrive while that track is read. Asking as each track
        // ended (until 2026-12-16) settled such a pressing's tracks as mismatches.
        var unsettled: [(n: Int, i: Int)] = []
        var lines: [Int: (String, String)] = [:]
        func settle(_ n: Int, _ t: BinXLDTrack) {
            unsettled.removeAll { $0.n == n }
            guard let before = facts[n], before.ripped else { return }
            let r = disc.xld.result(forTrack: t.number, settleAccurateRip: true)
            let f = Ripper.facts(r, decoded: before.decodedCRC32, secondPass: false)
            facts[n] = f
            arText[n] = Ripper.accurateRipText(r)
            reporter?.trackRead(TrackReadResult(track: n, pass: .copy, facts: f, accurateRipText: arText[n]!))
            if let l = lines[n] { say(l.0 + arText[n]! + l.1) }
        }
        func settleThoseReady() {
            for u in unsettled where disc.xld.postTrackSamplesCommitted(forTrack: tracks[u.i].number) { settle(u.n, tracks[u.i]) }
        }
        for (i, t) in tracks.enumerated() where t.isAudio && wanted.contains(Int(t.number)) {
            let n = Int(t.number)
            let (index, length) = Ripper.span(of: i, in: tracks, includeHTOA: DriveConstants.includeHiddenTrackOneAudio)
            let name = fileName(n)
            names[n] = name
            let path = discDir.appendingPathComponent(name).path
            let started = Date()
            var checkedEarlier = unsettled.isEmpty
            do {
                try disc.xld.ripTrack(t.number, index: index, length: length, toFile: path, testMode: false,
                                      compressionLevel: DriveConstants.flacCompressionLevel,
                                      verifyEncoding: DriveConstants.flacVerify) { [weak self] p in
                    self?.reporter?.read(ReadProgress(p, track: n, pass: .copy))
                    // The track before has its post-track samples once this one is 2,352 samples in.
                    if !checkedEarlier, p.done >= 2352 { checkedEarlier = true; settleThoseReady() }
                }
            } catch {
                reporter?.endProgress()
                if BinXLDCancelRequested() {
                    report.cancelled = true
                    say("Cancelled. Nothing was put under the album's name; the partial rip is in \(work.url.lastPathComponent) (hidden). `bin unfinished --remove` moves it to the Trash.")
                    return report
                }
                say("Track \(n): \(error.localizedDescription)")
                var f = TrackFacts(); f.ripped = false
                facts[n] = f
                continue
            }
            reporter?.endProgress()
            let r = disc.xld.result(forTrack: t.number, settleAccurateRip: false)
            try FLACFile.writeTags(path, Tags.comments(album: album, track: n, trackTotal: trackTotal,
                                                       disc: Tags.DiscFacts(isrc: t.isrc, mcn: disc.xld.mcn, preEmphasis: t.preEmphasis),
                                                       encoder: Bin.encoderTag))
            let decoded = FLACFile.decodedCRC(path)
            facts[n] = Ripper.facts(r, decoded: decoded, secondPass: false)
            lines[n] = (String(format: "Track %02d  %@  CRC32 %08X  decoded %@  ",
                               n, TimeFormat.msf(length), r.crc32, decoded.map { String(format: "%08X", $0) } ?? "FAILED"),
                        String(format: "  errors %d  %.0fs", r.readErrors + r.skipped, Date().timeIntervalSince(started)))
            unsettled.append((n, i))
            // The last track needs no samples after it; any other waits for the next track's read.
            if disc.xld.postTrackSamplesCommitted(forTrack: t.number) { settle(n, t) }
            else { reporter?.trackRead(TrackReadResult(track: n, pass: .copy, facts: facts[n]!, accurateRipText: "")) }
        }
        // Whatever is still waiting: the next track wasn't read (it failed, it is a data track, or it wasn't
        // asked for). Its first samples are read for the purpose, as XLD does for a track it skips.
        for u in unsettled {
            if let after = postTrackIndex(of: u.i) { _ = disc.xld.commitPostTrackSamples(forTrack: tracks[u.i].number, from: after) }
            settle(u.n, tracks[u.i])
        }

        // Second pass where AccurateRip can't vouch (RP3). AccurateRip's
        // answer per track is final only once every track is read (XLD
        // checks neighbouring tracks for offset), so this runs after.
        for (i, t) in tracks.enumerated() where t.isAudio && wanted.contains(Int(t.number)) {
            let n = Int(t.number)
            guard var f = facts[n], f.ripped else { continue }
            let r0 = disc.xld.result(forTrack: t.number)
            f = Ripper.facts(r0, decoded: f.decodedCRC32, secondPass: false)
            arText[n] = Ripper.accurateRipText(r0)
            facts[n] = f
            guard f.needsSecondPass else { continue }
            let (index, length) = Ripper.span(of: i, in: tracks, includeHTOA: DriveConstants.includeHiddenTrackOneAudio)
            do {
                try disc.xld.ripTrack(t.number, index: index, length: length, toFile: nil, testMode: true,
                                      compressionLevel: 0, verifyEncoding: false) { [weak self] p in
                    self?.reporter?.read(ReadProgress(p, track: n, pass: .secondRead))
                }
            } catch {
                reporter?.endProgress()
                if BinXLDCancelRequested() {
                    report.cancelled = true
                    say("Cancelled. Nothing was put under the album's name; the partial rip is in \(work.url.lastPathComponent) (hidden).")
                    return report
                }
                say("Track \(n), second read: \(error.localizedDescription)")
                continue
            }
            reporter?.endProgress()
            let r = disc.xld.result(forTrack: t.number)
            facts[n] = Ripper.facts(r, decoded: f.decodedCRC32, secondPass: true)
            reporter?.trackRead(TrackReadResult(track: n, pass: .secondRead, facts: facts[n]!, accurateRipText: arText[n] ?? ""))
            say(String(format: "Track %02d  second read CRC32 %08X  %@", n, r.crc32Test, r.crc32Test == r.crc32 ? "agrees" : "DISAGREES"))
        }

        // Outcomes (RP4).
        for t in audio where wanted.contains(Int(t.number)) {
            let n = Int(t.number)
            var f = facts[n] ?? { var x = TrackFacts(); x.ripped = false; return x }()
            f.otherTracksMatchAccurateRip = facts.contains { $0.key != n && $0.value.vouchedForByAccurateRip }
            report.tracks.append(TrackReport(number: n, fileName: names[n] ?? "", facts: f,
                                             verdict: Outcomes.verdict(f), accurateRipText: arText[n] ?? ""))
        }
        report.album = Outcomes.album(report.tracks.map(\.verdict.outcome))
        let suspect = report.album == .suspect

        // Cue sheet (XLD's writer; only for a whole disc), cover, log.
        disc.xld.saveCueSheet()
        if let cover { try cover.jpeg.write(to: work.url.appendingPathComponent(Naming.coverFileName)) }

        var summary = RipSummary()
        summary.accurateRipDiscID = disc.accurateRipID.string
        summary.musicBrainzDiscID = disc.musicBrainzDiscID
        summary.notes = report.notes
        if let id = album.releaseID { summary.notes.insert("Metadata: MusicBrainz release \(id)", at: 0) }
        else { summary.notes.insert("Metadata: \(album.source.rawValue)", at: 0) }
        summary.notes.append(cover == nil ? "No cover" : "Cover: \(cover!.width)×\(cover!.height)\(cover!.resized ? ", scaled down" : "") from the Cover Art Archive")
        summary.tracks = report.tracks.map { tr in
            var detail: String
            switch tr.verdict.outcome {
            case .accurate: detail = tr.accurateRipText
            case .consistent: detail = tr.verdict.reasons.joined(separator: "; ") + ", second read agrees"
            case .suspect: detail = tr.verdict.reasons.joined(separator: "; ")
            }
            return RipSummary.Track(number: tr.number, outcome: tr.verdict.outcome, crc32: tr.facts.crc32, detail: detail)
        }

        // The final paths, for the log.
        let finalAlbum: URL
        if let existing = placement.existingAlbumFolder {
            let s = suspect || AlbumState.anyDiscSuspect(existing)
            finalAlbum = existing.deletingLastPathComponent()
                .appendingPathComponent(Naming.withoutSuspectSuffix(existing.lastPathComponent) + (s ? Naming.suspectSuffix : ""))
        } else {
            finalAlbum = placement.root.appendingPathComponent(placement.albumFolderName + (suspect ? Naming.suspectSuffix : ""))
        }
        let log = LogText.rewrite(disc.xld.logString(), xldDriveString: disc.xld.driveString, enclosure: disc.enclosure,
                                  workingPath: work.url.path, finalPath: finalAlbum.path) + summary.text()
        try log.data(using: .utf8)!.write(to: discDir.appendingPathComponent(sidecar + ".log"))

        if BinXLDCancelRequested() {
            report.cancelled = true
            say("Cancelled before the rip was moved into place; it is in \(work.url.lastPathComponent) (hidden).")
            return report
        }
        let albumURL = try work.moveIntoPlace(suspect: suspect)
        report.albumFolder = albumURL
        report.discFolder = placement.discFolderName.map { albumURL.appendingPathComponent($0) } ?? albumURL
        report.workingFolder = nil
        return report
    }

    // MARK: - One track again (RP7)

    public struct ReripResult: Sendable {
        public var number: Int
        public var old: Outcome?
        public var new: Verdict
        /// What this read found, for showing it (whether or not it replaced the earlier rip).
        public var facts: TrackFacts
        public var replaced: Bool
        public var albumFolder: URL
    }

    /// Rips one track of an album already ripped from this disc. The better
    /// result replaces the worse (a tie keeps the earlier file); the log
    /// records both. A track whose first read failed has no file to take
    /// its name and tags from: those come from `album`, which is then needed.
    public func rerip(discFolder: URL, track n: Int, album: AlbumMetadata? = nil, options: RipOptions) throws -> ReripResult {
        let fm = FileManager.default
        guard let logURL = (try fm.contentsOfDirectory(at: discFolder, includingPropertiesForKeys: nil)).first(where: { $0.pathExtension == "log" }) else {
            throw RipError("No log in \(discFolder.path); re-rip needs the folder a Bin rip made.")
        }
        let logText = try String(contentsOf: logURL, encoding: .utf8)
        let ids = RipSummary.discIDs(inLog: logText)
        guard ids.accurateRip == disc.accurateRipID.string else {
            throw RipError("The disc in the drive (\(disc.accurateRipID.string)) isn't the one this folder was ripped from (\(ids.accurateRip ?? "no disc ID in its log")).")
        }
        guard let i = disc.tracks.firstIndex(where: { Int($0.number) == n && $0.isAudio }) else {
            throw RipError("Track \(n) isn't an audio track on this disc.")
        }
        let t = disc.tracks[i]
        let audioNumbers = disc.audioTracks.map { Int($0.number) }
        let prefix = String(format: audioNumbers.count >= 100 ? "%03d. " : "%02d. ", n)
        let existing = (try fm.contentsOfDirectory(at: discFolder, includingPropertiesForKeys: nil))
            .first(where: { $0.pathExtension == "flac" && $0.lastPathComponent.hasPrefix(prefix) })
        // Where the track's file goes and the tags it gets: the earlier file's, or for a track that was never
        // written (its read failed, RP6), the album's fields.
        let target: URL
        let tags: [String]
        if let existing {
            target = existing
            tags = FLACFile.readTags(existing.path)
        } else if let album {
            target = discFolder.appendingPathComponent(Ripper.trackFileName(album: album, audioNumbers: audioNumbers, track: n))
            tags = Tags.comments(album: album, track: n, trackTotal: audioNumbers.count,
                                 disc: Tags.DiscFacts(isrc: t.isrc, mcn: disc.xld.mcn, preEmphasis: t.preEmphasis),
                                 encoder: Bin.encoderTag)
        } else {
            throw RipError("Track \(n) has no file in \(discFolder.lastPathComponent): its first read failed, so its name and tags have to come from the album's fields. Re-rip it from Bin's window with the disc in.")
        }
        let latest = RipSummary.latestOutcomes(inLog: logText)
        let old = latest[n]?.outcome

        say(loadAccurateRip(options.useAccurateRip))
        disc.xld.prepareRip(withOffset: options.readOffset, retryCount: options.retryCount,
                            checkInconsistency: true, trustARResult: true,
                            includeHTOA: DriveConstants.includeHiddenTrackOneAudio, cueFileName: nil,
                            title: "Re-rip of track \(n)", artist: "")
        let temp = discFolder.appendingPathComponent(".bin-rerip-\(n).flac")
        try? fm.removeItem(at: temp)
        let (index, length) = Ripper.span(of: i, in: disc.tracks, includeHTOA: DriveConstants.includeHiddenTrackOneAudio)

        let f: TrackFacts, verdict: Verdict, replace: Bool, r: BinXLDTrackResult
        do {
            try disc.xld.ripTrack(t.number, index: index, length: length, toFile: temp.path, testMode: false,
                                  compressionLevel: DriveConstants.flacCompressionLevel, verifyEncoding: DriveConstants.flacVerify) { [weak self] p in
                self?.reporter?.read(ReadProgress(p, track: n, pass: .copy))
            }
            reporter?.endProgress()
            try FLACFile.writeTags(temp.path, tags)
            // The next track isn't read here, so the samples after this one are read for the purpose before
            // AccurateRip is asked (a match at another pressing's offset needs them; see `rip`).
            if let after = postTrackIndex(of: i) { _ = disc.xld.commitPostTrackSamples(forTrack: t.number, from: after) }
            var facts = Ripper.facts(disc.xld.result(forTrack: t.number), decoded: FLACFile.decodedCRC(temp.path), secondPass: false)
            if facts.needsSecondPass {
                try disc.xld.ripTrack(t.number, index: index, length: length, toFile: nil, testMode: true,
                                      compressionLevel: 0, verifyEncoding: false) { [weak self] p in
                    self?.reporter?.read(ReadProgress(p, track: n, pass: .secondRead))
                }
                reporter?.endProgress()
                facts = Ripper.facts(disc.xld.result(forTrack: t.number), decoded: facts.decodedCRC32, secondPass: true)
            }
            facts.otherTracksMatchAccurateRip = latest.contains { $0.key != n && $0.value.outcome == .accurate }
            f = facts
            verdict = Outcomes.verdict(f)
            // The better replaces the worse. With no earlier file the new one is kept whatever it is (RP6); with
            // an earlier file whose outcome the log doesn't give, only a read that isn't SUSPECT replaces it.
            replace = existing == nil ? true : (old.map { verdict.outcome > $0 } ?? (verdict.outcome != .suspect))
            r = disc.xld.result(forTrack: t.number)
            if replace {
                try WorkingFolderFlush.flush(temp)
                if let existing {
                    var trashed: NSURL?
                    try fm.trashItem(at: existing, resultingItemURL: &trashed)
                    do { try fm.moveItem(at: temp, to: target) }
                    catch {
                        // Never an album without its track: the earlier file comes back.
                        if let back = trashed as URL? { try? fm.moveItem(at: back, to: existing) }
                        throw error
                    }
                } else {
                    try fm.moveItem(at: temp, to: target)
                }
            } else {
                try fm.removeItem(at: temp)
            }
        } catch {
            // A re-rip that stops, by Cancel or a failure in either read, leaves nothing of itself in the album
            // (OUT13); one that failed is noted in the log (RP7).
            reporter?.endProgress()
            try? fm.removeItem(at: temp)
            if !BinXLDCancelRequested(), let h = try? FileHandle(forWritingTo: logURL) {
                h.seekToEndOfFile()
                h.write("\n\n===== Re-rip of track \(n): failed =====\n\n    Error : \(Ripper.describe(error))\n    The earlier rip is as it was.\n".data(using: .utf8)!)
                try? h.close()
            }
            throw error
        }

        // Log both (RP7).
        var s = RipSummary()
        s.title = "Bin summary: re-rip of track \(n), " + (existing == nil ? "the first rip of it that was written" : replace ? "replaced the earlier rip" : "kept the earlier rip")
        s.accurateRipDiscID = disc.accurateRipID.string
        s.musicBrainzDiscID = disc.musicBrainzDiscID
        s.notes = ["Earlier: \(existing == nil ? "not ripped" : old?.description ?? "unknown"). This read: \(verdict.outcome) (\(Ripper.accurateRipText(r))\(verdict.reasons.isEmpty ? "" : "; " + verdict.reasons.joined(separator: "; ")))"]
        let kept = replace ? verdict.outcome : (old ?? verdict.outcome)
        let keptCRC = replace ? f.crc32 : (latest[n]?.crc32 ?? 0)
        let detail: String
        if !replace { detail = "earlier rip kept" }
        else {
            switch verdict.outcome {
            case .accurate: detail = Ripper.accurateRipText(r)
            case .consistent: detail = verdict.reasons.joined(separator: "; ") + ", second read agrees"
            case .suspect: detail = verdict.reasons.joined(separator: "; ")
            }
        }
        s.tracks = [RipSummary.Track(number: n, outcome: kept, crc32: keptCRC, detail: detail)]
        // The album line covers every track, not just this one: the others' latest outcomes from the log.
        var all = latest.mapValues(\.outcome)
        all[n] = kept
        s.albumOutcome = Outcomes.album(Array(all.values))
        let xldText = LogText.rewrite(disc.xld.logString(), xldDriveString: disc.xld.driveString, enclosure: disc.enclosure,
                                      workingPath: temp.path, finalPath: target.path)
        let appended = "\n\n===== Re-rip of track \(n) =====\n\n" + xldText + s.text()
        let h = try FileHandle(forWritingTo: logURL)
        h.seekToEndOfFile()
        h.write(appended.data(using: .utf8)!)
        try h.close()

        // The album's suspect mark follows its logs (OUT9).
        let albumDir = Naming.isDiscFolder(discFolder.lastPathComponent) ? discFolder.deletingLastPathComponent() : discFolder
        let albumURL = try AlbumState.setSuspect(albumDir, AlbumState.anyDiscSuspect(albumDir))
        return ReripResult(number: n, old: old, new: verdict, facts: f, replaced: replace, albumFolder: albumURL)
    }

    /// An error in words: Bin's own as they are written, the system's by their description for people.
    public static func describe(_ error: Error) -> String {
        if !(type(of: error) is AnyClass) { return String(describing: error) }
        return error.localizedDescription
    }
}

extension ReadProgress {
    init(_ p: BinXLDReadProgress, track: Int, pass: ReadPass) {
        self.init(track: track, pass: pass, done: p.done, total: p.total, reReads: Int(p.reReads), failures: Int(p.failures))
    }
}

enum WorkingFolderFlush {
    static func flush(_ url: URL) throws {
        let fd = open(url.path, O_RDONLY)
        guard fd >= 0 else { throw RipError("Can't open \(url.path) to flush it.") }
        defer { close(fd) }
        if fcntl(fd, F_FULLFSYNC) != 0 && fsync(fd) != 0 { throw RipError("Couldn't flush \(url.path).") }
    }
}
