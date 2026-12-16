import Testing
import Foundation
import ImageIO
@testable import BinMetadata

func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

@Suite struct DiscIDs {
    // OK Computer (UK CD), disc ID rdosqrxASN.ZqF.d.5pPhHtgVyA- as
    // MusicBrainz lists it; offsets there include the 150-sector lead-in.
    static let okComputer = DiscTOC(
        tracks: [150, 21480, 50242, 70320, 90180, 112625, 132247, 141047, 158345, 179735, 196875, 216347]
            .enumerated().map { DiscTOC.Track(number: $0.offset + 1, startSector: $0.element - 150, isAudio: true) },
        leadOutSector: 240687 - 150)

    @Test func matchesMusicBrainz() {
        #expect(MusicBrainzDiscID.compute(DiscIDs.okComputer) == "rdosqrxASN.ZqF.d.5pPhHtgVyA-")
    }
    @Test func tocString() {
        #expect(MusicBrainzDiscID.tocString(DiscIDs.okComputer).hasPrefix("1+12+240687+150+21480+"))
    }
    @Test func enhancedCDLeavesOutTheDataTrack() {
        var toc = DiscIDs.okComputer
        toc.tracks.append(DiscTOC.Track(number: 13, startSector: 250000, isAudio: false))
        toc.leadOutSector = 300000
        // Audio session ends 11,400 sectors before the data track.
        #expect(MusicBrainzDiscID.tocString(toc).hasPrefix("1+12+\(250000 - 11400 + 150)+150+"))
    }
}

@Suite struct MusicBrainzParsing {
    @Test func candidates() throws {
        let c = try MusicBrainzParser.candidates(fromDiscIDResponse: try fixture("discid"))
        #expect(c.count == 1)
        #expect(c[0].id == "044ba5bf-fccd-4730-91ea-cd85c96d6cd1")
        #expect(c[0].title == "Plant a Tree or Die")
        #expect(c[0].country == "US")
        #expect(c[0].barcode == "738442280826")
        #expect(c[0].summary.contains("1994"))
    }

    @Test func release() throws {
        let a = try MusicBrainzParser.album(fromRelease: try fixture("release"), discID: "RXy6k.VQvG2TGJDqfmkSZKb8irk-", trackCount: 12)
        #expect(a.album == "Plant a Tree or Die")
        #expect(a.albumArtist == "Tree")
        #expect(a.originalYear == "1994")
        #expect(a.tracks.count == 12)
        #expect(a.tracks[0].title == "Freedom Rock")
        #expect(a.tracks[0].artist == "Tree")
        #expect(a.tracks[0].recordingID != nil)
        #expect(a.genre == "Alternative Rock")   // release group's, most-voted first
        #expect(!a.isCompilation)
        #expect(a.discTotal == 1)
    }

    static let compilation = """
    {"id":"r1","title":"Give 'Em The Boot","date":"1997-08-12","barcode":"0123","disambiguation":"",
     "artist-credit":[{"name":"Various Artists","joinphrase":"","artist":{"id":"89ad4ac3-39f7-470e-963a-56509c546377","name":"Various Artists"}}],
     "label-info":[{"catalog-number":"86500-2","label":{"name":"Hellcat"}}],
     "release-group":{"id":"g1","first-release-date":"1997-08-12","genres":[]},
     "genres":[{"name":"ska punk","count":3},{"name":"punk","count":1}],
     "media":[
       {"position":1,"track-count":2,"discs":[{"id":"other"}],"tracks":[
         {"id":"t1","title":"A","recording":{"id":"rec1","isrcs":["USX1"]},"artist-credit":[{"name":"Rancid","joinphrase":"","artist":{"id":"a1","name":"Rancid"}}]},
         {"id":"t2","title":"B","recording":{"id":"rec2"},"artist-credit":[{"name":"The Slackers","joinphrase":"","artist":{"id":"a2","name":"The Slackers"}}]}]},
       {"position":2,"track-count":2,"discs":[{"id":"THIS"}],"tracks":[
         {"id":"t3","title":"C","recording":{"id":"rec3"},"artist-credit":[{"name":"Hepcat","joinphrase":" & ","artist":{"id":"a3","name":"Hepcat"}},{"name":"Rx Bandits","joinphrase":"","artist":{"id":"a4","name":"Rx Bandits"}}]},
         {"id":"t4","title":"D","recording":{"id":"rec4"}}]}]}
    """

    @Test func compilationSecondDisc() throws {
        let a = try MusicBrainzParser.album(fromRelease: Data(Self.compilation.utf8), discID: "THIS", trackCount: 2)
        #expect(a.isCompilation)
        #expect(a.albumArtistForFolder == "Various Artists")
        #expect(a.discNumber == 2)
        #expect(a.discTotal == 2)
        #expect(a.tracks.map(\.title) == ["C", "D"])
        #expect(a.tracks[0].artist == "Hepcat & Rx Bandits")
        #expect(a.tracks[0].artistIDs == ["a3", "a4"])
        #expect(a.tracks[1].artist == "Various Artists")   // no credit of its own: the album's
        #expect(a.label == "Hellcat")
        #expect(a.catalogNumber == "86500-2")
        #expect(a.genre == "Ska Punk")
    }

    @Test func editionNotes() {
        #expect(MusicBrainzParser.editionNote(fromDisambiguation: "Expanded Edition") == "Expanded Edition")
        #expect(MusicBrainzParser.editionNote(fromDisambiguation: "2009 remaster") == "2009 remaster")
        #expect(MusicBrainzParser.editionNote(fromDisambiguation: "US pressing") == "")
    }
}

@Suite struct TagSet {
    @Test func fields() {
        var a = AlbumMetadata()
        a.album = "Give 'Em The Boot"; a.albumArtist = "Various Artists"; a.isCompilation = true
        a.date = "1997-08-12"; a.originalDate = "1997"; a.genre = "Ska Punk"; a.label = "Hellcat"
        a.catalogNumber = "86500-2"; a.barcode = "0123"; a.releaseID = "r1"; a.releaseGroupID = "g1"; a.discID = "d1"
        a.albumArtistIDs = ["va"]
        var t = TrackMetadata(number: 1, title: "A", artist: "Rancid")
        t.recordingID = "rec1"; t.trackID = "t1"; t.artistIDs = ["a1"]; t.isrc = "FROMDB"
        a.tracks = [t]
        let c = Tags.comments(album: a, track: 1, trackTotal: 20, disc: .init(isrc: "FROMDISC", preEmphasis: true), encoder: "Bin")
        for want in ["TITLE=A", "ARTIST=Rancid", "ALBUM=Give 'Em The Boot", "ALBUMARTIST=Various Artists",
                     "TRACKNUMBER=1", "TRACKTOTAL=20", "DISCNUMBER=1", "DISCTOTAL=1", "DATE=1997-08-12",
                     "ORIGINALDATE=1997", "GENRE=Ska Punk", "LABEL=Hellcat", "CATALOGNUMBER=86500-2", "BARCODE=0123",
                     "ISRC=FROMDISC", "COMPILATION=1", "PRE_EMPHASIS=1", "MUSICBRAINZ_ALBUMID=r1",
                     "MUSICBRAINZ_RELEASEGROUPID=g1", "MUSICBRAINZ_TRACKID=rec1", "MUSICBRAINZ_RELEASETRACKID=t1",
                     "MUSICBRAINZ_ARTISTID=a1", "MUSICBRAINZ_ALBUMARTISTID=va", "MUSICBRAINZ_DISCID=d1", "ENCODER=Bin"] {
            #expect(c.contains(want), "missing \(want)")
        }
    }
    @Test func blanksAreLeftOut() {
        var a = AlbumMetadata()
        a.tracks = [TrackMetadata(number: 1, title: "", artist: "")]
        let c = Tags.comments(album: a, track: 1, trackTotal: 1, disc: .init(), encoder: "Bin")
        #expect(!c.contains { $0.hasPrefix("TITLE=") || $0.hasPrefix("GENRE=") || $0.hasPrefix("COMPILATION=") })
    }
    @Test func cdText() {
        let a = Tags.fromCDText(album: "Album", albumArtist: "Artist", tracks: [(1, "One", nil), (2, "Two", "Guest")])
        #expect(a.source == .cdText)
        #expect(a.tracks[0].artist == "Artist")
        #expect(a.tracks[1].artist == "Guest")
        let none = Tags.fromCDText(album: nil, albumArtist: nil, tracks: [(1, nil, nil)])
        #expect(none.source == .none)
        #expect(none.tracks[0].title == "")
    }
}

@Suite struct Covers {
    func image(_ w: Int, _ h: Int, jpeg: Bool) throws -> Data {
        let ctx = try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(red: 0.8, green: 0.2, blue: 0.1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let img = try #require(ctx.makeImage())
        let out = NSMutableData()
        let type = (jpeg ? "public.jpeg" : "public.png") as CFString
        let dest = try #require(CGImageDestinationCreateWithData(out, type, 1, nil))
        CGImageDestinationAddImage(dest, img, nil)
        #expect(CGImageDestinationFinalize(dest))
        return out as Data
    }

    @Test func smallJPEGKeptAsIs() throws {
        let d = try image(600, 600, jpeg: true)
        let r = try #require(try CoverArt.prepare(d))
        #expect(r.jpeg == d)
        #expect(!r.resized)
    }
    @Test func largeScaledToLimit() throws {
        let r = try #require(try CoverArt.prepare(try image(4000, 3000, jpeg: true)))
        #expect(r.resized)
        #expect(r.width == 3000)
        #expect(r.height == 2250)
    }
    @Test func pngBecomesJPEG() throws {
        let r = try #require(try CoverArt.prepare(try image(500, 500, jpeg: false)))
        #expect(r.jpeg.starts(with: [0xFF, 0xD8]))
        #expect(r.width == 500)
    }
}

@Suite struct MediumChoice {
    /// A release of two CDs with the same number of tracks and a DVD, none with a disc ID attached.
    static func release(dvd: Bool = true) -> Data {
        func medium(_ position: Int, _ format: String, _ titles: [String], _ seconds: [Int]) -> [String: Any] {
            ["position": position, "format": format, "track-count": titles.count, "discs": [],
             "tracks": zip(titles, seconds).map { ["title": $0.0, "length": $0.1 * 1000] }]
        }
        var media = [medium(1, "CD", ["One A", "One B", "One C"], [200, 210, 220]),
                     medium(2, "CD", ["Two A", "Two B", "Two C"], [100, 300, 150])]
        if dvd { media.append(medium(3, "DVD-Video", ["Film"], [3000])) }
        return try! JSONSerialization.data(withJSONObject: ["id": "r", "title": "Set", "media": media])
    }
    static func toc(_ seconds: [Int]) -> DiscTOC {
        var start = 0
        var tracks: [DiscTOC.Track] = []
        for (i, s) in seconds.enumerated() {
            tracks.append(DiscTOC.Track(number: i + 1, startSector: start, isAudio: true))
            start += s * 75
        }
        return DiscTOC(tracks: tracks, leadOutSector: start)
    }

    @Test func theDiscWhoseLengthsMatch() throws {
        let two = try MusicBrainzParser.album(fromRelease: Self.release(), discID: "x", trackCount: 3, toc: Self.toc([101, 299, 150]))
        #expect(two.discNumber == 2)
        #expect(two.tracks.first?.title == "Two A")
        let one = try MusicBrainzParser.album(fromRelease: Self.release(), discID: "x", trackCount: 3, toc: Self.toc([200, 211, 219]))
        #expect(one.discNumber == 1)
        #expect(one.tracks.first?.title == "One A")
    }
    @Test func aDVDIsNotADiscToRip() throws {
        let a = try MusicBrainzParser.album(fromRelease: Self.release(), discID: "x", trackCount: 3, toc: Self.toc([200, 210, 220]))
        #expect(a.discTotal == 2)
        var media = try JSONSerialization.jsonObject(with: Self.release()) as! [String: Any]
        media["media"] = [(media["media"] as! [[String: Any]])[0], (media["media"] as! [[String: Any]])[2]]
        let single = try MusicBrainzParser.album(fromRelease: JSONSerialization.data(withJSONObject: media), discID: "x", trackCount: 3)
        #expect(single.discTotal == 1)
        #expect(single.discNumber == 1)
    }
}
