// BinMetadata: what Bin knows about an album, where it came from, and the
// tags it becomes (PRD "Metadata and artwork", MD1-MD9).

import Foundation

/// The disc's table of contents, in sectors from the start of the program
/// area (LBA, without the 150-sector lead-in), as XLD reads it.
public struct DiscTOC: Equatable, Sendable {
    public struct Track: Equatable, Sendable {
        public var number: Int
        public var startSector: Int
        public var isAudio: Bool
        public init(number: Int, startSector: Int, isAudio: Bool) {
            self.number = number; self.startSector = startSector; self.isAudio = isAudio
        }
    }
    public var tracks: [Track]
    /// Sector after the last sector of the disc (lead-out).
    public var leadOutSector: Int
    public init(tracks: [Track], leadOutSector: Int) {
        self.tracks = tracks; self.leadOutSector = leadOutSector
    }
}

public struct TrackMetadata: Equatable, Sendable {
    public var number: Int
    public var title: String
    public var artist: String
    public var artistIDs: [String] = []
    public var recordingID: String?
    public var trackID: String?
    public var isrc: String?
    public init(number: Int, title: String, artist: String) {
        self.number = number; self.title = title; self.artist = artist
    }
}

public enum MetadataSource: String, Sendable {
    case musicBrainz = "MusicBrainz"
    case cdText = "CD-Text"
    case none = "none"
}

public struct AlbumMetadata: Equatable, Sendable {
    public var source: MetadataSource = .none
    /// Album artist as credited, for tags ("Justice & Gesaffelstein").
    public var albumArtist: String = ""
    /// Album artist for the folder name: credited names joined with commas.
    public var albumArtistForFolder: String = ""
    public var albumArtistIDs: [String] = []
    public var album: String = ""
    public var edition: String = ""
    /// Year of the album's first release (folder name, OUT5).
    public var originalYear: String = ""
    /// This edition's date (DATE tag).
    public var date: String = ""
    /// First release date of the release group (ORIGINALDATE tag).
    public var originalDate: String = ""
    public var genre: String = ""
    public var label: String = ""
    public var catalogNumber: String = ""
    public var barcode: String = ""
    public var isCompilation = false
    public var releaseID: String?
    public var releaseGroupID: String?
    public var discID: String?
    public var discNumber = 1
    public var discTotal = 1
    public var tracks: [TrackMetadata] = []

    public init() {}

    public func track(_ n: Int) -> TrackMetadata? { tracks.first { $0.number == n } }
}

/// One release that matches the disc, with what tells it apart (MD2).
public struct ReleaseCandidate: Equatable, Sendable {
    public var id: String
    public var title: String
    public var artist: String
    public var date: String
    public var country: String
    public var label: String
    public var catalogNumber: String
    public var barcode: String
    public var disambiguation: String
    public var mediumCount: Int
    public var format: String

    public init(id: String, title: String, artist: String, date: String, country: String, label: String,
                catalogNumber: String, barcode: String, disambiguation: String, mediumCount: Int, format: String) {
        self.id = id; self.title = title; self.artist = artist; self.date = date; self.country = country
        self.label = label; self.catalogNumber = catalogNumber; self.barcode = barcode
        self.disambiguation = disambiguation; self.mediumCount = mediumCount; self.format = format
    }

    public var summary: String {
        var parts: [String] = []
        parts.append("\(artist) - \(title)")
        if !disambiguation.isEmpty { parts.append("(\(disambiguation))") }
        let facts = [date, country, label, catalogNumber.isEmpty ? "" : "cat. \(catalogNumber)",
                     barcode.isEmpty ? "" : "barcode \(barcode)",
                     mediumCount > 1 ? "\(mediumCount) discs" : "", format].filter { !$0.isEmpty }
        return parts.joined(separator: " ") + (facts.isEmpty ? "" : " · " + facts.joined(separator: " · "))
    }
}
