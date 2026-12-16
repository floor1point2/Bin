// BinNaming: every rule that turns metadata into a folder or file name
// (PRD "Files and folders", OUT3, OUT6, OUT7, OUT8, OUT9, OUT12). Each rule
// is one constant or one short function here, so a decision on an open
// question is a one-line change. The tests in Tests/BinNamingTests pin them.

import Foundation

public enum Naming {

    // MARK: Rules (open questions 1, 3, 4, 8 decide these)

    /// Between artist and album in a folder name (OUT3).
    public static let artistAlbumSeparator = " . "
    /// Suffix on a suspect album's folder (OUT9, open question 8).
    public static let suspectSuffix = " [SUSPECT]"
    /// Between number and title in a track file name (OUT6, open question 1).
    public static let trackNumberSeparator = ". "
    /// Between track artist and title when track artists differ (OUT6).
    public static let trackArtistSeparator = " - "
    /// Several artists in a folder name are joined with this (OUT3).
    public static let artistJoiner = ", "
    public static let unknownArtist = "Unknown Artist"
    public static let unknownAlbum = "Unknown Album"
    public static let coverFileName = "Cover.jpg"
    public static let trackExtension = "flac"

    /// A colon in a name (OUT12, open question 4). Measured on the library
    /// 2026-12-11: of 100 albums with a colon in the ALBUM tag, about half
    /// drop it (": " becomes " ", "Danzig II: Lucifuge" is
    /// "Danzig II Lucifuge"), 17 use "- ", the rest were renamed by hand. A
    /// colon between two characters ("76:14", "Toy:Box") mostly became "-".
    public static func replacingColons(_ s: String) -> String {
        var out = s.replacingOccurrences(of: ": ", with: " ")
        out = out.replacingOccurrences(of: ":", with: "-")
        return out
    }

    // MARK: Names as the user sees them in Finder

    /// `Artist . Album [Edition] (Year)`, with ` [SUSPECT]` when suspect.
    public static func albumFolder(artist: String, album: String, edition: String?, year: String?, suspect: Bool = false) -> String {
        var name = nonEmpty(artist) ?? unknownArtist
        name += artistAlbumSeparator + (nonEmpty(album) ?? unknownAlbum)
        if let e = nonEmpty(edition) { name += " [\(e)]" }
        if let y = nonEmpty(year) { name += " (\(y))" }
        if suspect { name += suspectSuffix }
        return name
    }

    /// `Disc N`, not zero-padded (OUT7).
    public static func discFolder(_ disc: Int) -> String { "Disc \(disc)" }

    /// Whether a folder's name is a disc folder's: `Disc N`, or `Disc N M`
    /// as Keep Both numbers a second rip of one. Not an album that happens
    /// to start with the word ("Disc Jockey . Album (1999)").
    public static func isDiscFolder(_ name: String) -> Bool {
        let parts = name.split(separator: " ", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3, parts[0] == "Disc" else { return false }
        return parts.dropFirst().allSatisfy { !$0.isEmpty && $0.allSatisfy(\.isNumber) }
    }

    /// The most bytes an album folder's name may take before anything is
    /// added to it: the suspect suffix and Keep Both's number (" 99") must
    /// still fit in 255 (a 255-byte name failed when the rip turned out
    /// suspect, after the whole disc was read).
    public static let albumFolderMaxBytes = 255 - suspectSuffix.utf8.count - 4
    /// The same for the cue sheet's and the log's base name, with room for
    /// ".cue" and ".log".
    public static let sidecarMaxBytes = 255 - 4

    /// `NN. Title.flac`, or `NN. Artist - Title.flac` when track artists
    /// differ; three digits on a disc with 100 tracks or more (OUT6).
    public static func trackFile(number: Int, trackCount: Int, title: String, artist: String?) -> String {
        let digits = trackCount >= 100 ? 3 : 2
        let num = String(format: "%0\(digits)d", number)
        let t = nonEmpty(title) ?? "Track \(num)"
        if let a = nonEmpty(artist) {
            return num + trackNumberSeparator + a + trackArtistSeparator + t + "." + trackExtension
        }
        return num + trackNumberSeparator + t + "." + trackExtension
    }

    /// Track artists go in file names when they differ across the album.
    public static func trackArtistsDiffer(_ artists: [String]) -> Bool {
        Set(artists.map { $0.trimmingCharacters(in: .whitespaces) }).count > 1
    }

    /// Base name of the cue sheet and log: `Artist - Album`, with
    /// ` (Disc N)` when the release has several discs (OUT8).
    public static func sidecarBase(artist: String, album: String, disc: Int?) -> String {
        var s = (nonEmpty(artist) ?? unknownArtist) + " - " + (nonEmpty(album) ?? unknownAlbum)
        if let d = disc { s += " (Disc \(d))" }
        return s
    }

    /// Several credited artists joined for a folder name (OUT3).
    public static func joinArtists(_ names: [String]) -> String {
        names.filter { !$0.isEmpty }.joined(separator: artistJoiner)
    }

    // MARK: Folder state

    public static func isSuspect(folderName: String) -> Bool { folderName.hasSuffix(suspectSuffix) }

    public static func withoutSuspectSuffix(_ folderName: String) -> String {
        isSuspect(folderName: folderName) ? String(folderName.dropLast(suspectSuffix.count)) : folderName
    }

    // MARK: Names on disk (OUT12)

    /// The name to create on disk for a name as the user should see it.
    /// Kept as the metadata gives it except: colons per `replacingColons`;
    /// a slash, which Finder shows for ":" stored on disk, is stored as ":"
    /// so it reads as a slash in Finder (as `AC/DC` in the library); leading
    /// dots are removed so the item isn't hidden; and a name over 255 UTF-8
    /// bytes is shortened at a word, keeping its extension.
    public static func fileSystemName(_ display: String, maxBytes: Int = 255) -> String {
        var name = replacingColons(display).replacingOccurrences(of: "/", with: ":")
        name = name.replacingOccurrences(of: "\u{0}", with: "")
        while name.hasPrefix(".") { name.removeFirst() }
        name = name.trimmingCharacters(in: .whitespaces)
        if name.isEmpty { name = "Untitled" }
        return shortened(name, maxBytes: maxBytes)
    }

    /// Shortens to at most `maxBytes` UTF-8 bytes at a word boundary,
    /// keeping a short extension (`.flac`, `.log`, `.cue`, `.jpg`).
    public static func shortened(_ name: String, maxBytes: Int) -> String {
        if name.utf8.count <= maxBytes { return name }
        var stem = name
        var ext = ""
        // An extension is a few letters or digits after the last dot, not "Vol. 2".
        if let dot = name.lastIndex(of: "."), name.distance(from: dot, to: name.endIndex) <= 6,
           name[name.index(after: dot)...].allSatisfy({ $0.isLetter || $0.isNumber }), name.index(after: dot) != name.endIndex {
            stem = String(name[..<dot])
            ext = String(name[dot...])
        }
        let budget = maxBytes - ext.utf8.count
        var cut = ""
        for ch in stem {
            if (cut + String(ch)).utf8.count > budget { break }
            cut.append(ch)
        }
        if let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) > budget / 2 {
            cut = String(cut[..<space])
        }
        return cut.trimmingCharacters(in: .whitespaces) + ext
    }

    static func nonEmpty(_ s: String?) -> String? {
        guard let s else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}
