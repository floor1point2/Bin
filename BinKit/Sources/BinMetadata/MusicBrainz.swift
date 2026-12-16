import Foundation

// MusicBrainz lookup by disc ID (MD1, MD2), written new against the
// current web service (https://musicbrainz.org/doc/MusicBrainz_API).
// Requests are rate limited to one a second, as MusicBrainz asks, and carry
// a generic User-Agent with no personal details.

public struct HTTPError: Error, CustomStringConvertible {
    public let status: Int
    public let url: URL
    public var description: String { "HTTP \(status) from \(url.host ?? "")" }
}

/// Synchronous HTTP for a command-line tool, with a minimum interval between
/// requests to one host.
public final class HTTPClient: @unchecked Sendable {
    public static let userAgent = "Bin/0.1 (personal CD ripper)"
    private let minInterval: TimeInterval
    private var last = Date.distantPast
    private let lock = NSLock()
    private let session: URLSession

    public init(minInterval: TimeInterval, timeout: TimeInterval = 20) {
        self.minInterval = minInterval
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = timeout
        cfg.httpAdditionalHeaders = ["User-Agent": HTTPClient.userAgent]
        session = URLSession(configuration: cfg)
    }

    /// GET, retried with a growing pause when the server says it's busy
    /// (503, MusicBrainz's answer to too many requests).
    public func get(_ url: URL, accept: String? = nil) throws -> (Data, HTTPURLResponse) {
        var attempt = 0
        while true {
            let (d, r) = try getOnce(url, accept: accept)
            attempt += 1
            if r.statusCode != 503 || attempt >= 5 { return (d, r) }
            Thread.sleep(forTimeInterval: Double(attempt) * 2)
        }
    }

    func getOnce(_ url: URL, accept: String?) throws -> (Data, HTTPURLResponse) {
        lock.lock()
        let wait = minInterval - Date().timeIntervalSince(last)
        if wait > 0 { Thread.sleep(forTimeInterval: wait) }
        last = Date()
        lock.unlock()

        var req = URLRequest(url: url)
        if let accept { req.setValue(accept, forHTTPHeaderField: "Accept") }
        final class Box: @unchecked Sendable { var data: Data?; var resp: URLResponse?; var error: Error? }
        let box = Box()
        let sem = DispatchSemaphore(value: 0)
        session.dataTask(with: req) { d, r, e in
            box.data = d; box.resp = r; box.error = e
            sem.signal()
        }.resume()
        sem.wait()
        if let e = box.error { throw e }
        guard let http = box.resp as? HTTPURLResponse else { throw HTTPError(status: 0, url: url) }
        return (box.data ?? Data(), http)
    }
}

public final class MusicBrainzClient: @unchecked Sendable {
    let http = HTTPClient(minInterval: 1.1)
    let base = URL(string: "https://musicbrainz.org/ws/2/")!

    public init() {}

    /// Releases with this disc ID, or failing that, releases whose TOC
    /// matches (MusicBrainz's fuzzy TOC lookup). Empty when none.
    public func releases(discID: String, toc: DiscTOC) throws -> [ReleaseCandidate] {
        var comps = URLComponents(url: base.appendingPathComponent("discid/\(discID)"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            URLQueryItem(name: "toc", value: MusicBrainzDiscID.tocString(toc)),
            URLQueryItem(name: "cdstubs", value: "no"),
            URLQueryItem(name: "inc", value: "artist-credits labels"),
            URLQueryItem(name: "fmt", value: "json"),
        ]
        let (data, resp) = try http.get(comps.url!)
        if resp.statusCode == 404 { return [] }
        guard resp.statusCode == 200 else { throw HTTPError(status: resp.statusCode, url: comps.url!) }
        return try MusicBrainzParser.candidates(fromDiscIDResponse: data)
    }

    /// The full release, reduced to the medium in the drive. `toc` tells
    /// the discs of a set apart when the disc ID isn't attached to any.
    public func album(releaseID: String, discID: String?, trackCount: Int, toc: DiscTOC? = nil) throws -> AlbumMetadata {
        var comps = URLComponents(url: base.appendingPathComponent("release/\(releaseID)"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [
            URLQueryItem(name: "inc", value: "artist-credits labels recordings release-groups genres isrcs discids media"),
            URLQueryItem(name: "fmt", value: "json"),
        ]
        let (data, resp) = try http.get(comps.url!)
        guard resp.statusCode == 200 else { throw HTTPError(status: resp.statusCode, url: comps.url!) }
        return try MusicBrainzParser.album(fromRelease: data, discID: discID, trackCount: trackCount, toc: toc)
    }
}

public enum MusicBrainzParser {
    typealias JSON = [String: Any]

    public static let variousArtistsID = "89ad4ac3-39f7-470e-963a-56509c546377"

    public struct ParseError: Error, CustomStringConvertible {
        public let description: String
    }

    static func object(_ data: Data) throws -> JSON {
        guard let o = try JSONSerialization.jsonObject(with: data) as? JSON else {
            throw ParseError(description: "MusicBrainz answered with something that isn't a JSON object")
        }
        return o
    }

    /// Credited string ("A & B feat. C"), the names alone, and their IDs.
    static func credit(_ any: Any?) -> (credited: String, names: [String], ids: [String]) {
        guard let parts = any as? [JSON] else { return ("", [], []) }
        var credited = ""
        var names: [String] = []
        var ids: [String] = []
        for p in parts {
            let artist = p["artist"] as? JSON
            let name = (p["name"] as? String) ?? (artist?["name"] as? String) ?? ""
            credited += name + ((p["joinphrase"] as? String) ?? "")
            names.append(name)
            if let id = artist?["id"] as? String { ids.append(id) }
        }
        return (credited, names, ids)
    }

    static func labelInfo(_ release: JSON) -> (label: String, catalog: String) {
        guard let infos = release["label-info"] as? [JSON] else { return ("", "") }
        let labels = infos.compactMap { ($0["label"] as? JSON)?["name"] as? String }
        let catalogs = infos.compactMap { $0["catalog-number"] as? String }
        func uniq(_ a: [String]) -> [String] { var seen = Set<String>(); return a.filter { seen.insert($0).inserted } }
        return (uniq(labels).joined(separator: "; "), uniq(catalogs).joined(separator: "; "))
    }

    public static func candidates(fromDiscIDResponse data: Data) throws -> [ReleaseCandidate] {
        let root = try object(data)
        let releases = (root["releases"] as? [JSON]) ?? []
        return releases.map { r in
            let (label, catalog) = labelInfo(r)
            let media = (r["media"] as? [JSON]) ?? []
            let formats = Array(Set(media.compactMap { $0["format"] as? String })).sorted()
            return ReleaseCandidate(
                id: r["id"] as? String ?? "",
                title: r["title"] as? String ?? "",
                artist: credit(r["artist-credit"]).credited,
                date: r["date"] as? String ?? "",
                country: r["country"] as? String ?? "",
                label: label, catalogNumber: catalog,
                barcode: r["barcode"] as? String ?? "",
                disambiguation: r["disambiguation"] as? String ?? "",
                mediumCount: media.count,
                format: formats.joined(separator: ", "))
        }
    }

    /// The edition note for the folder name (OUT3). MusicBrainz has no
    /// edition field; a release's disambiguation is used when it reads like
    /// one ("Expanded Edition", "2009 Remaster"), not when it describes a
    /// pressing ("US pressing", "club edition" is still an edition).
    public static func editionNote(fromDisambiguation d: String) -> String {
        let words = ["edition", "deluxe", "remaster", "expanded", "anniversary", "bonus", "version", "reissue", "collector"]
        let lower = d.lowercased()
        return words.contains(where: { lower.contains($0) }) ? d : ""
    }

    /// The most-voted genre, in title case ("reggae" -> "Reggae") (MD6).
    static func genre(_ obj: JSON?) -> String {
        guard let genres = obj?["genres"] as? [JSON], !genres.isEmpty else { return "" }
        let best = genres.max { ($0["count"] as? Int ?? 0) < ($1["count"] as? Int ?? 0) }
        guard let name = best?["name"] as? String else { return "" }
        return name.split(separator: " ").map { w in
            w.split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: "-")
        }.joined(separator: " ")
    }

    /// How far a medium's track lengths are from the disc's, in seconds
    /// summed over the tracks; a track with no length in MusicBrainz counts
    /// as far off.
    static func lengthDistance(_ medium: JSON, _ toc: DiscTOC) -> Double {
        let audio = toc.tracks.filter(\.isAudio)
        let tracks = (medium["tracks"] as? [JSON]) ?? []
        var total = 0.0
        for (i, t) in audio.enumerated() {
            let next = toc.tracks.first { $0.number == t.number + 1 }
            let end = next.map { $0.isAudio ? $0.startSector : $0.startSector - 11_400 } ?? toc.leadOutSector
            let seconds = Double(end - t.startSector) / 75
            if i < tracks.count, let ms = tracks[i]["length"] as? Double ?? (tracks[i]["length"] as? Int).map(Double.init) {
                total += abs(ms / 1000 - seconds)
            } else {
                total += 600
            }
        }
        return total
    }

    public static func album(fromRelease data: Data, discID: String?, trackCount: Int, toc: DiscTOC? = nil) throws -> AlbumMetadata {
        let r = try object(data)
        var a = AlbumMetadata()
        a.source = .musicBrainz
        a.releaseID = r["id"] as? String
        a.album = r["title"] as? String ?? ""
        let c = credit(r["artist-credit"])
        a.albumArtist = c.credited
        a.albumArtistIDs = c.ids
        a.isCompilation = c.ids.contains(variousArtistsID)
        a.albumArtistForFolder = a.isCompilation ? "Various Artists" : c.names.joined(separator: ", ")
        a.edition = editionNote(fromDisambiguation: r["disambiguation"] as? String ?? "")
        a.date = r["date"] as? String ?? ""
        a.barcode = r["barcode"] as? String ?? ""
        (a.label, a.catalogNumber) = labelInfo(r)
        let group = r["release-group"] as? JSON
        a.releaseGroupID = group?["id"] as? String
        a.originalDate = group?["first-release-date"] as? String ?? ""
        let yearSource = a.originalDate.isEmpty ? a.date : a.originalDate
        a.originalYear = String(yearSource.prefix(4))
        a.genre = genre(r)
        if a.genre.isEmpty { a.genre = genre(group) }
        a.discID = discID

        let media = (r["media"] as? [JSON]) ?? []
        // Discs to rip (OUT7): a DVD or Blu-ray in the same release is not one of them, so a CD with a DVD
        // gets no `Disc 1` folder. A medium with no format given counts as a CD.
        func isCD(_ m: JSON) -> Bool { (m["format"] as? String).map { $0.uppercased().contains("CD") } ?? true }
        let cds = media.filter(isCD)
        let discs = cds.isEmpty ? media : cds
        a.discTotal = max(discs.count, 1)
        // The medium in the drive: the one listing this disc ID; else, of those with the same number of tracks,
        // the one whose track lengths are nearest the disc's (two discs of a set often have the same count:
        // taking the first gave disc 2 the titles and the folder of disc 1).
        var medium = discs.first { m in
            ((m["discs"] as? [JSON]) ?? []).contains { ($0["id"] as? String) == discID }
        }
        if medium == nil {
            let same = discs.filter { ($0["track-count"] as? Int) == trackCount }
            if same.count > 1, let toc {
                medium = same.min { lengthDistance($0, toc) < lengthDistance($1, toc) }
            } else {
                medium = same.first
            }
        }
        guard let m = medium ?? discs.first else {
            throw ParseError(description: "the release has no media")
        }
        // Its number among the discs to rip, not among every medium.
        let position = m["position"] as? Int
        a.discNumber = (discs.firstIndex { ($0["position"] as? Int) == position && position != nil }).map { $0 + 1 } ?? position ?? 1
        for (i, t) in ((m["tracks"] as? [JSON]) ?? []).enumerated() {
            let rec = t["recording"] as? JSON
            let tc = credit(t["artist-credit"] ?? rec?["artist-credit"])
            var tm = TrackMetadata(number: i + 1,
                                   title: t["title"] as? String ?? rec?["title"] as? String ?? "",
                                   artist: tc.credited.isEmpty ? a.albumArtist : tc.credited)
            tm.artistIDs = tc.ids
            tm.recordingID = rec?["id"] as? String
            tm.trackID = t["id"] as? String
            tm.isrc = (rec?["isrcs"] as? [String])?.first
            a.tracks.append(tm)
        }
        return a
    }
}
