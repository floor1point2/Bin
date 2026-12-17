// Debug only: every state of the window from fixed data, to see and screenshot the states a real disc can't
// easily reach (wrong drive, consistent, suspect, several releases), against design/mockups. Driven by launch
// arguments, as Cue's harnesses are:
//   Bin.app/Contents/MacOS/Bin -BinState done-suspect [-BinSnapshot /path/to.png] [-BinAlbum "A long title"]
//   [-BinCover /path/to/cover.jpg] [-BinClean YES]
// States: no-drive, no-disc, disc-read, choose-release, ripping, done-accurate, done-consistent, done-suspect,
// wrong-drive. With -BinState the drive and the disc are not watched: nothing touches the drive.

#if DEBUG
import AppKit
import BinMetadata
import BinRip
import SwiftUI

@MainActor
enum DebugStates {
    /// The first test disc as the mockups show it (Tree, Plant a Tree or Die, 1994).
    static let titles = ["Freedom Rock", "Negative Hippie", "Johnny Bravo", "Try", "Not Afraid", "Put the Wood to Her",
                         "My Brain", "Any Dog", "Surf Aids", "Squatter's Rights", "Engulfed", "Save the Whales"]
    static let seconds = [151, 186, 95, 173, 167, 44, 385, 209, 261, 93, 145, 114]

    /// Applies `-BinState`; true if it did (and the app should not watch the drive).
    static func apply(to m: RipModel) -> Bool {
        guard let state = UserDefaults.standard.string(forKey: "BinState") else { return false }
        m.debugFixture = true
        m.drive = DriveConstants.enclosure
        m.mechanism = DriveConstants.mechanism
        m.config.ripLocation = Config.defaultRipLocation
        let tracks = seconds.enumerated().map { DiscTrack(number: $0.offset + 1, length: Int64($0.element) * 44_100) }
        func fill() {
            m.tracks = tracks
            var a = AlbumMetadata()
            a.source = .musicBrainz
            a.albumArtist = "Tree"; a.albumArtistForFolder = "Tree"; a.album = "Plant a Tree or Die"
            a.originalYear = "1994"; a.date = "1994"; a.genre = "Alternative Rock"; a.releaseID = "044ba5bf"
            a.tracks = titles.enumerated().map { TrackMetadata(number: $0.offset + 1, title: $0.element, artist: "Tree") }
            // -BinAlbum: another album title, to see how a long one lays out.
            if let title = UserDefaults.standard.string(forKey: "BinAlbum") { a.album = title }
            // -BinArtist, -BinDiscs: a long artist, and a set of several discs (this one is disc 2).
            if let artist = UserDefaults.standard.string(forKey: "BinArtist") { a.albumArtist = artist; a.albumArtistForFolder = artist }
            let discs = UserDefaults.standard.integer(forKey: "BinDiscs")
            if discs > 1 { a.discTotal = discs; a.discNumber = 2 }
            // -BinCover: an image file as the album's cover (for screenshots; nothing is written).
            if let path = UserDefaults.standard.string(forKey: "BinCover") { m.coverImage = NSImage(contentsOfFile: path) }
            m.album = a
            m.map = DiscReadMap(lengths: Dictionary(uniqueKeysWithValues: tracks.map { ($0.number, $0.length) }))
            m.rows = Dictionary(uniqueKeysWithValues: tracks.map { ($0.number, RowState.waiting) })
            m.discOpen = true
            m.device = "/dev/disk4"
        }
        func accurate() -> TrackFacts {
            var f = TrackFacts(); f.accurateRipStatus = 5; f.accurateRipConfidence = 3; f.accurateRipSubmissions = 3
            f.crc32 = 1; f.decodedCRC32 = 1; return f
        }
        func read(_ n: Int, to fraction: Double = 1, reReadsAt: [Double] = [], failuresAt: [Double] = []) {
            guard let total = m.map.tracks[n]?.total else { return }
            var re = 0, fail = 0
            let steps = 52
            for i in 1...steps {
                let done = Int64(Double(total) * Double(i) / Double(steps))
                guard Double(done) <= Double(total) * fraction + 1 else { break }
                let lo = Double(i - 1) / Double(steps), hi = Double(i) / Double(steps)
                re += reReadsAt.filter { $0 >= lo && $0 < hi }.count
                fail += failuresAt.filter { $0 >= lo && $0 < hi }.count
                m.map.apply(ReadProgress(track: n, pass: .copy, done: done, total: total, reReads: re, failures: fail))
            }
        }
        func report(_ outcome: (Int) -> (Verdict, TrackFacts)) {
            var r = RipReport()
            r.albumFolder = URL(fileURLWithPath: Config.defaultRipLocation).appendingPathComponent(AlbumNames.folder(m.album))
            r.discFolder = r.albumFolder
            for t in tracks {
                let (v, f) = outcome(t.number)
                r.tracks.append(TrackReport(number: t.number, fileName: "", facts: f, verdict: v, accurateRipText: ""))
                m.rows[t.number] = .outcome(v, f)
            }
            r.album = Outcomes.album(r.tracks.map(\.verdict.outcome))
            if r.album == .suspect, let u = r.albumFolder { r.albumFolder = u.deletingLastPathComponent().appendingPathComponent(u.lastPathComponent + " [SUSPECT]") }
            m.report = r
            m.screen = .done
            m.ejected = true
            m.discOpen = false
        }

        switch state {
        case "no-drive":
            m.drive = nil; m.mechanism = nil; m.screen = .noDrive
        case "no-disc":
            m.screen = .noDisc
        case "disc-read":
            fill()
            m.discLine = "Ready · MusicBrainz 1 release · US 1994 · Cherrydisc 2 2808-2"
            m.screen = .ready
        case "choose-release":
            fill()
            func c(_ d: String, _ country: String, _ label: String, _ cat: String, _ bar: String, _ dis: String) -> ReleaseCandidate {
                ReleaseCandidate(id: UUID().uuidString, title: "Plant a Tree or Die", artist: "Tree", date: d, country: country, label: label,
                                 catalogNumber: cat, barcode: bar, disambiguation: dis, mediumCount: 1, format: "CD")
            }
            m.candidates = [c("1994", "US", "Cherrydisc", "2 2808-2", "738442280826", ""),
                            c("1994", "US", "Cherrydisc", "CD-2808 promo", "", "promo"),
                            c("1996", "DE", "[Example label]", "[Catalog no.]", "[Barcode]", "reissue")]
            m.discLine = "12 tracks · 33:43 · MusicBrainz 3 releases"
            m.screen = .choosing
        case "ripping":
            fill()
            for n in 1...6 { read(n); m.rows[n] = .read(accurate()) }
            // Track 6 is read but AccurateRip hasn't been asked about it yet (it waits for track 7's first samples).
            var waiting = TrackFacts(); waiting.accurateRipSettled = false; waiting.crc32 = 1; waiting.decodedCRC32 = 1
            m.rows[6] = .read(waiting)
            read(7, to: 0.5, reReadsAt: [0.2, 0.235])
            m.rows[7] = .reading(.copy)
            m.currentTrack = 7
            m.currentPass = .copy
            m.currentDone = Int64(192 * 44_100)
            m.speed = 6.2
            let done = Double(m.map.done), left = 228.0
            m.started = Date().addingTimeInterval(-left * done / (Double(m.map.total) - done))
            m.screen = .ripping
        case "done-accurate":
            fill()
            // -BinClean YES: no re-reads in track 7 (for the README's and the site's picture, where two grey cells
            // in a yellow row read as a fault at a glance).
            let clean = UserDefaults.standard.bool(forKey: "BinClean")
            for n in 1...12 { read(n, reReadsAt: n == 7 && !clean ? [0.2, 0.235] : []) }
            m.elapsed = 441
            report { _ in (Verdict(outcome: .accurate, reasons: []), accurate()) }
        case "done-consistent":
            fill()
            for n in 1...12 { read(n) }
            m.elapsed = 878
            report { _ in
                var f = TrackFacts(); f.accurateRipStatus = 1; f.crc32 = 1; f.testCRC32 = 1; f.decodedCRC32 = 1
                return (Verdict(outcome: .consistent, reasons: ["not in AccurateRip"]), f)
            }
        case "done-suspect":
            fill()
            for n in 1...12 {
                switch n {
                case 7: read(n, reReadsAt: [0.2, 0.235])
                case 9: read(n, reReadsAt: [0.32, 0.36, 0.52], failuresAt: [0.4, 0.44, 0.48])
                case 10: read(n, reReadsAt: [0.04, 0.08, 0.12])
                default: read(n)
                }
            }
            m.elapsed = 512
            // -BinSuspects 2: track 4 too, as the second test disc (two reads that disagree).
            let two = UserDefaults.standard.integer(forKey: "BinSuspects") > 1
            report { n in
                if two, n == 4 {
                    var f = TrackFacts(); f.accurateRipStatus = 4; f.crc32 = 1; f.testCRC32 = 2; f.decodedCRC32 = 1
                    f.otherTracksMatchAccurateRip = true
                    return (Outcomes.verdict(f), f)
                }
                guard n == 9 else { return (Verdict(outcome: .accurate, reasons: []), accurate()) }
                var f = TrackFacts(); f.accurateRipStatus = 4; f.inconsistency = 14; f.crc32 = 1; f.testCRC32 = 2; f.decodedCRC32 = 1
                f.otherTracksMatchAccurateRip = true
                return (Outcomes.verdict(f), f)
            }
        case "wrong-drive":
            m.drive = DriveIdentity(vendor: "Pioneer", product: "DVR-TS08", revision: "Q81D")
            m.mechanism = DriveIdentity(vendor: "PIONEER", product: "DVD-RW  DVRTS08", revision: "Q81D")
            m.screen = .wrongDrive
        case "wrong-mechanism":
            // Another Apple SuperDrive: the same name outside, an earlier mechanism inside.
            m.mechanism = DriveIdentity(vendor: "HL-DT-ST", product: "DVDRW  GX40N", revision: "RQ00")
            m.screen = .wrongDrive
        case "looking-up":
            fill()
            m.album = AlbumMetadata()
            m.album.tracks = tracks.map { TrackMetadata(number: $0.number, title: "", artist: "") }
            m.lookingUp = true
            m.discLine = "12 tracks · 33:43 · looking up MusicBrainz"
            m.screen = .reading
        default:
            return false
        }
        return true
    }

    /// `-BinSnapshot path`: once the window is up, draws it into a PNG at 2× and quits.
    static func snapshotIfAsked() {
        guard let path = UserDefaults.standard.string(forKey: "BinSnapshot") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }), let view = window.contentView else { return }
            let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            NSApp.terminate(nil)
        }
    }
}
#endif
