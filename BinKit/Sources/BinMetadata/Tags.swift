import Foundation

/// The Vorbis comments Bin writes (MD5): the fields Cue reads plus the
/// MusicBrainz identifiers, in Picard's naming.
public enum Tags {

    public struct DiscFacts: Sendable {
        public var isrc: String?
        public var mcn: String?
        public var preEmphasis = false
        public init(isrc: String? = nil, mcn: String? = nil, preEmphasis: Bool = false) {
            self.isrc = isrc; self.mcn = mcn; self.preEmphasis = preEmphasis
        }
    }

    public static func comments(album a: AlbumMetadata, track n: Int, trackTotal: Int,
                                disc: DiscFacts, encoder: String) -> [String] {
        var out: [(String, String)] = []
        func add(_ k: String, _ v: String?) {
            guard let v, !v.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            out.append((k, v))
        }
        let t = a.track(n)
        add("TITLE", t?.title)
        add("ARTIST", t?.artist.isEmpty == false ? t?.artist : a.albumArtist)
        add("ALBUM", a.album)
        add("ALBUMARTIST", a.albumArtist)
        add("TRACKNUMBER", String(n))
        add("TRACKTOTAL", String(trackTotal))
        add("DISCNUMBER", String(a.discNumber))
        add("DISCTOTAL", String(a.discTotal))
        add("DATE", a.date)
        add("ORIGINALDATE", a.originalDate)
        add("GENRE", a.genre)
        add("LABEL", a.label)
        add("CATALOGNUMBER", a.catalogNumber)
        add("BARCODE", a.barcode)
        // The disc's own ISRC (read from the subchannel) wins over the database's.
        add("ISRC", disc.isrc ?? t?.isrc)
        if a.isCompilation { add("COMPILATION", "1") }
        if disc.preEmphasis { add("PRE_EMPHASIS", "1") }
        add("MUSICBRAINZ_ALBUMID", a.releaseID)
        add("MUSICBRAINZ_RELEASEGROUPID", a.releaseGroupID)
        add("MUSICBRAINZ_TRACKID", t?.recordingID)
        add("MUSICBRAINZ_RELEASETRACKID", t?.trackID)
        for id in t?.artistIDs ?? [] { add("MUSICBRAINZ_ARTISTID", id) }
        for id in a.albumArtistIDs { add("MUSICBRAINZ_ALBUMARTISTID", id) }
        add("MUSICBRAINZ_DISCID", a.discID)
        add("ENCODER", encoder)
        return out.map { "\($0.0)=\($0.1)" }
    }

    /// Fallback when MusicBrainz has nothing (MD3): CD-Text when the disc
    /// has it, otherwise blank fields for the user to fill.
    public static func fromCDText(album: String?, albumArtist: String?,
                                  tracks: [(number: Int, title: String?, artist: String?)]) -> AlbumMetadata {
        var a = AlbumMetadata()
        let hasText = (album?.isEmpty == false) || tracks.contains { $0.title?.isEmpty == false }
        a.source = hasText ? .cdText : .none
        a.album = album ?? ""
        a.albumArtist = albumArtist ?? ""
        a.albumArtistForFolder = a.albumArtist
        a.tracks = tracks.map { t in
            TrackMetadata(number: t.number, title: t.title ?? "", artist: t.artist ?? albumArtist ?? "")
        }
        return a
    }
}
