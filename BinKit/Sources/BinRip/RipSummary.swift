import Foundation

/// Bin's own section at the end of the log: one line per track with its
/// outcome, which `bin rerip` reads back (RP7). XLD's part of the log is
/// above it, unchanged apart from the header (OUT8).
public struct RipSummary: Equatable, Sendable {
    public struct Track: Equatable, Sendable {
        public var number: Int
        public var outcome: Outcome
        public var crc32: UInt32
        public var detail: String
        public init(number: Int, outcome: Outcome, crc32: UInt32, detail: String) {
            self.number = number; self.outcome = outcome; self.crc32 = crc32; self.detail = detail
        }
    }
    public var title: String = "Bin summary"
    public var accurateRipDiscID: String = ""
    public var musicBrainzDiscID: String = ""
    public var notes: [String] = []
    public var tracks: [Track] = []
    public init() {}

    /// The album's outcome when the summary lists only some of its tracks (a re-rip); else from the tracks listed.
    public var albumOutcome: Outcome?
    public var album: Outcome { albumOutcome ?? Outcomes.album(tracks.map(\.outcome)) }

    static let marker = "----- "

    public func text() -> String {
        var s = "\n\(RipSummary.marker)\(title)\n"
        s += "    AccurateRip disc ID : \(accurateRipDiscID)\n"
        s += "    MusicBrainz disc ID : \(musicBrainzDiscID)\n"
        for n in notes { s += "    Note : \(n)\n" }
        for t in tracks {
            s += String(format: "    Track %02d : %@ · CRC32 %08X · %@\n", t.number, t.outcome.description, t.crc32, t.detail)
        }
        s += "    Album    : \(album)\n"
        return s
    }

    /// Every track's latest outcome in a log: later sections (re-rips)
    /// override earlier ones.
    public static func latestOutcomes(inLog log: String) -> [Int: Track] {
        var out: [Int: Track] = [:]
        for line in log.split(separator: "\n", omittingEmptySubsequences: false) {
            let l = line.trimmingCharacters(in: .whitespaces)
            guard l.hasPrefix("Track "), l.count > 11 else { continue }
            let parts = l.components(separatedBy: " · ")
            guard parts.count >= 2 else { continue }
            let head = parts[0]   // "Track 03 : ACCURATE"
            let hp = head.components(separatedBy: " : ")
            guard hp.count == 2, let n = Int(hp[0].dropFirst(6)), let o = Outcome(word: hp[1]) else { continue }
            var crc: UInt32 = 0
            if parts[1].hasPrefix("CRC32 ") { crc = UInt32(parts[1].dropFirst(6), radix: 16) ?? 0 }
            out[n] = Track(number: n, outcome: o, crc32: crc, detail: parts.dropFirst(2).joined(separator: " · "))
        }
        return out
    }

    public static func discIDs(inLog log: String) -> (accurateRip: String?, musicBrainz: String?) {
        var ar: String?, mb: String?
        for line in log.split(separator: "\n") {
            let l = line.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("AccurateRip disc ID : ") { ar = String(l.dropFirst(22)) }
            if l.hasPrefix("MusicBrainz disc ID : ") { mb = String(l.dropFirst(22)) }
        }
        return (ar, mb)
    }
}

/// Bin's changes to XLD's log text (OUT8): the header names Bin and the
/// core revision, the drive line names the enclosure as stock XLD does and
/// the mechanism on the next line, and file paths are the final ones.
public enum LogText {
    public static func rewrite(_ xld: String, xldDriveString: String, enclosure: DriveIdentity?,
                               workingPath: String, finalPath: String) -> String {
        var lines = xld.components(separatedBy: "\n")
        if let i = lines.firstIndex(where: { $0.hasPrefix("X Lossless Decoder version ") }) {
            lines[i] = "Bin version \(Bin.version) (X Lossless Decoder \(Bin.xldCoreRevision) core)"
        }
        if let i = lines.firstIndex(where: { $0.hasPrefix("XLD extraction logfile from ") }) {
            lines[i] = "Bin extraction logfile from " + lines[i].dropFirst("XLD extraction logfile from ".count)
        }
        if let i = lines.firstIndex(of: "Used drive : \(xldDriveString)") {
            if let e = enclosure {
                lines[i] = "Used drive : \(e)"
                lines.insert("Mechanism  : \(xldDriveString)", at: i + 1)
            }
        }
        var s = lines.joined(separator: "\n")
        if !workingPath.isEmpty { s = s.replacingOccurrences(of: workingPath, with: finalPath) }
        return s
    }
}
