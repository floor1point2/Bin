// Track and album outcomes (PRD RP4).

import Foundation

public enum Outcome: Int, Comparable, Sendable, CustomStringConvertible {
    // Ordered worst first, so an album's outcome is the minimum.
    case suspect = 0
    case consistent = 1
    case accurate = 2

    public static func < (a: Outcome, b: Outcome) -> Bool { a.rawValue < b.rawValue }
    public var description: String {
        switch self {
        case .accurate: return "ACCURATE"
        case .consistent: return "CONSISTENT"
        case .suspect: return "SUSPECT"
        }
    }
    public init?(word: String) {
        switch word {
        case "ACCURATE": self = .accurate
        case "CONSISTENT": self = .consistent
        case "SUSPECT": self = .suspect
        default: return nil
        }
    }
}

/// What the rip of one track found, from XLD's result and Bin's checks.
public struct TrackFacts: Equatable, Sendable {
    /// XLDARStatus: 0 no query, 1 not found, 2 match, 3 match with another
    /// offset, 4 mismatch, 5 v2 match, 6 v2 with another offset, 7 v1+v2,
    /// 8 v1+v2 with another offset.
    public var accurateRipStatus: Int32 = 0
    /// False while AccurateRip hasn't been asked about the track yet: its
    /// answer is settled once the samples after the track are read (the
    /// status and confidence are then zero and say nothing).
    public var accurateRipSettled = true
    public var accurateRipConfidence: Int32 = 0
    public var accurateRipSubmissions: Int32 = 0
    public var crc32: UInt32 = 0
    /// CRC of the second read, when there was one (RP3).
    public var testCRC32: UInt32?
    public var readErrors: Int32 = 0
    public var skipped: Int32 = 0
    public var inconsistency: Int32 = 0
    /// The CRC of the FLAC file decoded after it was closed (RP13), nil if
    /// it could not be decoded.
    public var decodedCRC32: UInt32?
    /// The track's file was written (false if the read or encode failed).
    public var ripped = true
    /// Another track of the same disc matches AccurateRip, so the database
    /// has this pressing and a mismatch here can't be put down to it.
    public var otherTracksMatchAccurateRip = false
    public init() {}

    public var vouchedForByAccurateRip: Bool { [2, 3, 5, 6, 7, 8].contains(accurateRipStatus) }
    public var accurateRipMismatch: Bool { accurateRipStatus == 4 }
    public var hasReadErrors: Bool { readErrors > 0 || skipped > 0 || inconsistency > 0 }
    /// RP3: read again unless AccurateRip vouches for it.
    public var needsSecondPass: Bool { ripped && !vouchedForByAccurateRip }
}

public struct Verdict: Equatable, Sendable {
    public var outcome: Outcome
    public var reasons: [String]
    public init(outcome: Outcome, reasons: [String]) { self.outcome = outcome; self.reasons = reasons }
}

public enum Outcomes {
    /// RP4. ACCURATE: AccurateRip matches (any version, either offset of a
    /// pressing), and the file decodes to what was read. CONSISTENT: not
    /// vouched for, but two reads agree, no errors were reported and the
    /// file decodes to what was read; an AccurateRip mismatch counts only
    /// when no other track of the disc matches (a pressing the database may
    /// not have). SUSPECT: anything else, including a mismatch on a disc
    /// whose other tracks match, whatever the second read says (the user,
    /// 2026-12-11: two agreeing reads there more likely mean the drive
    /// misread the same way twice).
    public static func verdict(_ f: TrackFacts) -> Verdict {
        var reasons: [String] = []
        guard f.ripped else { return Verdict(outcome: .suspect, reasons: ["not ripped"]) }
        if f.decodedCRC32 == nil { reasons.append("the FLAC file could not be decoded") }
        else if f.decodedCRC32 != f.crc32 { reasons.append("the FLAC file does not decode to what was read") }
        if f.vouchedForByAccurateRip {
            return Verdict(outcome: reasons.isEmpty ? .accurate : .suspect, reasons: reasons)
        }
        if f.readErrors > 0 { reasons.append("\(f.readErrors) read error\(f.readErrors == 1 ? "" : "s")") }
        if f.skipped > 0 { reasons.append("\(f.skipped) skipped sector\(f.skipped == 1 ? "" : "s")") }
        if f.accurateRipMismatch && f.otherTracksMatchAccurateRip {
            reasons.append("the disc's other tracks match AccurateRip")
        }
        if f.inconsistency > 0 { reasons.append("\(f.inconsistency) inconsistent sector\(f.inconsistency == 1 ? "" : "s")") }
        if let t = f.testCRC32 {
            if t != f.crc32 { reasons.append(String(format: "two reads disagree (%08X, %08X)", f.crc32, t)) }
        } else {
            reasons.append("no second read")
        }
        if reasons.isEmpty {
            var notes: [String] = []
            if f.accurateRipMismatch { notes.append("does not match AccurateRip (\(f.accurateRipSubmissions) submissions)") }
            else if f.accurateRipStatus == 1 { notes.append("not in AccurateRip") }
            else { notes.append("AccurateRip not checked") }
            return Verdict(outcome: .consistent, reasons: notes)
        }
        if f.accurateRipMismatch { reasons.insert("does not match AccurateRip", at: 0) }
        return Verdict(outcome: .suspect, reasons: reasons)
    }

    public static func album(_ outcomes: [Outcome]) -> Outcome { outcomes.min() ?? .suspect }
}
