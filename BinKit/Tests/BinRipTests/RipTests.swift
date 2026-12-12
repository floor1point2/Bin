import Testing
import Foundation
@testable import BinRip
import BinFLAC
import BinNaming
import BinMetadata

// The first test disc (Tree, "Plant a Tree or Die"), as XLD read it on 2026-12-11.
let testDiscTOC = DiscTOC(
    tracks: [0, 11325, 25310, 32462, 45430, 57987, 61250, 90130, 105837, 125410, 132350, 143235]
        .enumerated().map { DiscTOC.Track(number: $0.offset + 1, startSector: $0.element, isAudio: true) },
    leadOutSector: 151787)

@Suite struct AccurateRipIDs {
    @Test func matchesXLDsLog() {
        let id = AccurateRipID(toc: testDiscTOC)
        #expect(id.string == "000efdf1-008e06b1-9707e70c")
        #expect(id.url.absoluteString == "http://www.accuraterip.com/accuraterip/1/f/d/dBAR-012-000efdf1-008e06b1-9707e70c.bin")
    }
    @Test func musicBrainzDiscID() {
        #expect(MusicBrainzDiscID.compute(testDiscTOC) == "RXy6k.VQvG2TGJDqfmkSZKb8irk-")
    }
}

@Suite struct OutcomeRules {
    func facts(ar: Int32, test: UInt32? = nil, errors: Int32 = 0, decoded: UInt32? = 0xABCD) -> TrackFacts {
        var f = TrackFacts()
        f.accurateRipStatus = ar; f.crc32 = 0xABCD; f.testCRC32 = test; f.readErrors = errors; f.decodedCRC32 = decoded
        return f
    }
    @Test func accurate() {
        for s: Int32 in [2, 3, 5, 6, 7, 8] {
            #expect(Outcomes.verdict(facts(ar: s)).outcome == .accurate)
            #expect(!facts(ar: s).needsSecondPass)
        }
    }
    @Test func accurateButFileBad() {
        #expect(Outcomes.verdict(facts(ar: 5, decoded: 0x1)).outcome == .suspect)
        #expect(Outcomes.verdict(facts(ar: 5, decoded: nil)).outcome == .suspect)
    }
    @Test func consistent() {
        #expect(facts(ar: 1).needsSecondPass)
        #expect(Outcomes.verdict(facts(ar: 1, test: 0xABCD)).outcome == .consistent)
        #expect(Outcomes.verdict(facts(ar: 0, test: 0xABCD)).outcome == .consistent)
        // A mismatch on a disc AccurateRip otherwise doesn't vouch for.
        let mismatch = Outcomes.verdict(facts(ar: 4, test: 0xABCD))
        #expect(mismatch.outcome == .consistent)
        #expect(mismatch.reasons.joined().contains("AccurateRip"))
    }
    @Test func suspect() {
        #expect(Outcomes.verdict(facts(ar: 1, test: 0x1234)).outcome == .suspect)
        #expect(Outcomes.verdict(facts(ar: 1, test: 0xABCD, errors: 2)).outcome == .suspect)
        #expect(Outcomes.verdict(facts(ar: 1)).outcome == .suspect)   // no second read
        var f = TrackFacts(); f.ripped = false
        #expect(Outcomes.verdict(f).outcome == .suspect)
        #expect(!f.needsSecondPass)
    }
    // Second test disc, track 7: mismatch, two agreeing clean reads, every
    // other track matching at 6/6.
    @Test func mismatchOnAMatchingDiscIsSuspect() {
        var f = facts(ar: 4, test: 0xABCD)
        f.otherTracksMatchAccurateRip = true
        let v = Outcomes.verdict(f)
        #expect(v.outcome == .suspect)
        #expect(v.reasons.joined().contains("other tracks match"))
        // Not in AccurateRip at all: other tracks' state doesn't apply.
        var g = facts(ar: 1, test: 0xABCD)
        g.otherTracksMatchAccurateRip = true
        #expect(Outcomes.verdict(g).outcome == .consistent)
    }
    @Test func albumIsWorstTrack() {
        #expect(Outcomes.album([.accurate, .consistent, .accurate]) == .consistent)
        #expect(Outcomes.album([.accurate, .suspect]) == .suspect)
        #expect(Outcomes.album([.accurate]) == .accurate)
    }
}

@Suite struct Logs {
    @Test func summaryRoundTrip() {
        var s = RipSummary()
        s.accurateRipDiscID = "000efdf1-008e06b1-9707e70c"
        s.musicBrainzDiscID = "RXy6k.VQvG2TGJDqfmkSZKb8irk-"
        s.tracks = [.init(number: 1, outcome: .accurate, crc32: 0x49A55E2C, detail: "AccurateRip v2, confidence 3/3"),
                    .init(number: 2, outcome: .suspect, crc32: 0x2422AD4C, detail: "two reads disagree")]
        let xld = "X Lossless Decoder ...\nAccurateRip Summary\n    Track 01 : OK (v2, confidence 3/3)\n"
        var log = xld + s.text()
        var o = RipSummary.latestOutcomes(inLog: log)
        #expect(o[1]?.outcome == .accurate)
        #expect(o[2]?.outcome == .suspect)
        #expect(o[2]?.crc32 == 0x2422AD4C)
        #expect(s.album == .suspect)
        #expect(RipSummary.discIDs(inLog: log).accurateRip == "000efdf1-008e06b1-9707e70c")
        // A re-rip appended later wins.
        var r = RipSummary(); r.title = "re-rip"
        r.tracks = [.init(number: 2, outcome: .consistent, crc32: 0x2422AD4C, detail: "")]
        log += "\n===== Re-rip of track 2 =====\n" + r.text()
        o = RipSummary.latestOutcomes(inLog: log)
        #expect(o[2]?.outcome == .consistent)
        #expect(o[1]?.outcome == .accurate)
    }

    /// A re-rip's summary lists one track but its album line is the whole album's: on the second test disc
    /// (2026-12-11) track 4's re-rip came back ACCURATE while track 7 stayed SUSPECT, and the line said ACCURATE.
    @Test func reripAlbumLineCoversEveryTrack() {
        var r = RipSummary(); r.title = "re-rip"
        r.tracks = [.init(number: 4, outcome: .accurate, crc32: 0x5A679AC5, detail: "AccurateRip v2, confidence 6/6")]
        #expect(r.album == .accurate)
        r.albumOutcome = Outcomes.album([.accurate, .accurate, .suspect])
        #expect(r.album == .suspect)
        #expect(r.text().contains("Album    : SUSPECT"))
    }

    @Test func headerAndDrive() {
        let xld = """
        X Lossless Decoder version 20250302 (r663 core, in Bin 0.0.1)

        XLD extraction logfile from 2026-12-11 17:44:57 -0800

        Tree / Plant a Tree or Die

        Used drive : HL-DT-ST DVDRW  GX50N (revision RR06)
        Media type : Pressed CD
            Filename : /x/.bin-unfinished-1/01. Freedom Rock.flac
        """
        let out = LogText.rewrite(xld, xldDriveString: "HL-DT-ST DVDRW  GX50N (revision RR06)", enclosure: DriveConstants.enclosure,
                                  workingPath: "/x/.bin-unfinished-1", finalPath: "/x/Tree . Plant a Tree or Die (1994)")
        let lines = out.components(separatedBy: "\n")
        #expect(lines[0] == "Bin version \(Bin.version) (X Lossless Decoder r663 core)")
        #expect(lines[2] == "Bin extraction logfile from 2026-12-11 17:44:57 -0800")
        #expect(out.contains("Used drive : Apple SuperDrive (revision 2.03)\nMechanism  : HL-DT-ST DVDRW  GX50N (revision RR06)\n"))
        #expect(out.contains("Filename : /x/Tree . Plant a Tree or Die (1994)/01. Freedom Rock.flac"))
    }
}

@Suite struct Drive {
    @Test func lock() {
        #expect(DriveLock.refusal(enclosure: DriveConstants.enclosure, mechanism: DriveConstants.mechanism) == nil)
        // INQUIRY padding and case don't matter.
        let padded = DriveIdentity(vendor: "HL-DT-ST ", product: "DVDRW GX50N", revision: "rr06")
        #expect(DriveLock.refusal(enclosure: DriveConstants.enclosure, mechanism: padded) == nil)
        let other = DriveIdentity(vendor: "HL-DT-ST", product: "DVDRW  GX40N", revision: "RR06")
        #expect(DriveLock.refusal(enclosure: DriveConstants.enclosure, mechanism: other) != nil)
        let newFirmware = DriveIdentity(vendor: "Apple", product: "SuperDrive", revision: "2.04")
        #expect(DriveLock.refusal(enclosure: newFirmware, mechanism: DriveConstants.mechanism) != nil)
        #expect(DriveLock.refusal(enclosure: nil, mechanism: DriveConstants.mechanism) != nil)
    }
    @Test func constants() {
        #expect(DriveConstants.readOffset == 6)
        #expect(DriveConstants.retryCount == 20)
        #expect(!DriveConstants.useC2Pointers)
        #expect(!DriveConstants.includeHiddenTrackOneAudio)
        #expect(DriveConstants.flacCompressionLevel == 8)
    }
}

func tempDir() throws -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("BinRipTests-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u.resolvingSymlinksInPath()
}

func write(_ text: String, _ url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try text.write(to: url, atomically: true, encoding: .utf8)
}

func summaryLog(_ outcome: Outcome) -> String {
    var s = RipSummary(); s.tracks = [.init(number: 1, outcome: outcome, crc32: 1, detail: "")]
    return s.text()
}

@Suite struct Folders {
    @Test func singleDiscFinishedOrAbsent() throws {
        let root = try tempDir()
        let p = try Placement.plan(root: root, albumFolderName: "A . B (2000)", disc: 1, discTotal: 1, choice: .ask)
        let w = try WorkingFolder(placement: p)
        #expect(w.url.lastPathComponent.hasPrefix(".bin-unfinished-"))
        try write("x", w.discURL.appendingPathComponent("01. X.flac"))
        // Before the move nothing is under the album's name.
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("A . B (2000)").path))
        #expect(WorkingFolder.unfinished(in: root).map(\.lastPathComponent) == [w.url.lastPathComponent])
        let dest = try w.moveIntoPlace(suspect: false)
        #expect(dest.lastPathComponent == "A . B (2000)")
        #expect(FileManager.default.fileExists(atPath: dest.appendingPathComponent("01. X.flac").path))
        #expect(WorkingFolder.unfinished(in: root).isEmpty)
    }

    @Test func suspectSuffix() throws {
        let root = try tempDir()
        let p = try Placement.plan(root: root, albumFolderName: "A . B (2000)", disc: 1, discTotal: 1, choice: .ask)
        let dest = try WorkingFolder(placement: p).moveIntoPlace(suspect: true)
        #expect(dest.lastPathComponent == "A . B (2000) [SUSPECT]")
    }

    @Test func neverOverwrite() throws {
        let root = try tempDir()
        try FileManager.default.createDirectory(at: root.appendingPathComponent("A . B (2000) [SUSPECT]"), withIntermediateDirectories: true)
        #expect(throws: PlacementError.self) {
            try Placement.plan(root: root, albumFolderName: "A . B (2000)", disc: 1, discTotal: 1, choice: .ask)
        }
        let both = try Placement.plan(root: root, albumFolderName: "A . B (2000)", disc: 1, discTotal: 1, choice: .keepBoth)
        #expect(both.albumFolderName == "A . B (2000) 2")
        let replace = try Placement.plan(root: root, albumFolderName: "A . B (2000)", disc: 1, discTotal: 1, choice: .replace)
        #expect(replace.replacing?.lastPathComponent == "A . B (2000) [SUSPECT]")
    }

    @Test func secondDiscJoinsAlbum() throws {
        let root = try tempDir()
        let album = root.appendingPathComponent("D . H [Expanded Edition] (1999)")
        try write("cover1", album.appendingPathComponent("Cover.jpg"))
        try write(summaryLog(.accurate), album.appendingPathComponent("Disc 1/D - H (Disc 1).log"))
        let p = try Placement.plan(root: root, albumFolderName: album.lastPathComponent, disc: 2, discTotal: 2, choice: .ask)
        #expect(p.existingAlbumFolder?.path == album.path)
        #expect(p.discFolderName == "Disc 2")
        let w = try WorkingFolder(placement: p)
        try write("x", w.discURL.appendingPathComponent("01. X.flac"))
        try write(summaryLog(.suspect), w.discURL.appendingPathComponent("D - H (Disc 2).log"))
        try write("cover2", w.url.appendingPathComponent("Cover.jpg"))
        let dest = try w.moveIntoPlace(suspect: true)
        #expect(dest.lastPathComponent == "D . H [Expanded Edition] (1999) [SUSPECT]")
        #expect(FileManager.default.fileExists(atPath: dest.appendingPathComponent("Disc 2/01. X.flac").path))
        #expect(try String(contentsOf: dest.appendingPathComponent("Cover.jpg"), encoding: .utf8) == "cover1")
        #expect(!FileManager.default.fileExists(atPath: w.url.path))
        // Disc 2 ripped again clean (via re-rip): the mark comes off.
        try write(summaryLog(.suspect) + summaryLog(.accurate), dest.appendingPathComponent("Disc 2/D - H (Disc 2).log"))
        let clean = try AlbumState.setSuspect(dest, AlbumState.anyDiscSuspect(dest))
        #expect(clean.lastPathComponent == "D . H [Expanded Edition] (1999)")
    }

    @Test func firstDiscOfSeveral() throws {
        let root = try tempDir()
        let p = try Placement.plan(root: root, albumFolderName: "D . H (1999)", disc: 1, discTotal: 2, choice: .ask)
        let w = try WorkingFolder(placement: p)
        #expect(w.discURL.lastPathComponent == "Disc 1")
        let dest = try w.moveIntoPlace(suspect: false)
        #expect(FileManager.default.fileExists(atPath: dest.appendingPathComponent("Disc 1").path))
    }

    @Test func discAlreadyThere() throws {
        let root = try tempDir()
        try FileManager.default.createDirectory(at: root.appendingPathComponent("D . H (1999)/Disc 1"), withIntermediateDirectories: true)
        #expect(throws: PlacementError.self) {
            try Placement.plan(root: root, albumFolderName: "D . H (1999)", disc: 1, discTotal: 2, choice: .ask)
        }
        let both = try Placement.plan(root: root, albumFolderName: "D . H (1999)", disc: 1, discTotal: 2, choice: .keepBoth)
        #expect(both.discFolderName == "Disc 1 2")
    }
}

@Suite struct Settings {
    @Test func configRoundTrip() throws {
        let f = try tempDir().appendingPathComponent("config.json")
        #expect(Config.load(from: f).effectiveRipLocation.hasSuffix("/Music/Bin"))
        var c = Config(); c.ripLocation = "/tmp/rips"; c.ejectWhenDone = false
        try c.save(to: f)
        #expect(Config.load(from: f) == c)
    }
    @Test func libraryIsNotARipLocation() throws {
        #expect(throws: RipLocation.Problem.self) { try RipLocation.check("/Volumes/Roon/Music") }
        let ok = try RipLocation.check(try tempDir().appendingPathComponent("new").path)
        #expect(FileManager.default.fileExists(atPath: ok.path))
    }
    @Test func space() throws {
        let d = try tempDir()
        #expect(RipLocation.shortfall(at: d, needed: 1) == nil)
        #expect(RipLocation.shortfall(at: d, needed: Int64.max / 2) != nil)
    }
}

/// Uses the first test rip when it is on this Mac (rips/ is not in git).
@Suite struct FLACFiles {
    static let track1 = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../../rips/2026-12-11-offset+6/01.flac").standardizedFileURL

    @Test(.enabled(if: FileManager.default.fileExists(atPath: track1.path)))
    func decodesToTheCRCXLDRead() {
        let r = bin_flac_decode(Self.track1.path)
        #expect(r.ok == 1)
        #expect(r.md5_ok == 1)
        #expect(r.crc32 == 0x49A55E2C)
    }

    @Test(.enabled(if: FileManager.default.fileExists(atPath: track1.path)))
    func tagsDoNotTouchAudio() throws {
        let copy = try tempDir().appendingPathComponent("t.flac")
        try FileManager.default.copyItem(at: Self.track1, to: copy)
        try FLACFile.writeTags(copy.path, ["TITLE=Freedom Rock", "ARTIST=Tree", "ALBUM=Plant: a Tree", "TITLE=é ü"])
        #expect(FLACFile.readTags(copy.path) == ["TITLE=Freedom Rock", "ARTIST=Tree", "ALBUM=Plant: a Tree", "TITLE=é ü"])
        #expect(FLACFile.decodedCRC(copy.path) == 0x49A55E2C)
    }

    @Test func notAFile() {
        #expect(bin_flac_decode("/nonexistent.flac").ok == 0)
        #expect(FLACFile.decodedCRC("/nonexistent.flac") == nil)
    }
}
