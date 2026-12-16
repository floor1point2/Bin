// Where a rip goes on disk (OUT7, OUT9, OUT10, OUT11). A rip is written into
// a hidden working folder in the rip location and moved into place only when
// every file is written, verified and flushed.

import Foundation
import BinNaming

public enum ExistingAlbumChoice: Sendable {
    /// Stop and tell the user (the default from the command line).
    case ask
    /// Keep both: the new folder gets a number.
    case keepBoth
    /// Move the old folder to the Trash.
    case replace
}

public struct PlacementError: Error, CustomStringConvertible {
    public let description: String
}

public struct Placement: Equatable, Sendable {
    public var root: URL
    /// Album folder name as it will be on disk, without the suspect suffix.
    public var albumFolderName: String
    /// `Disc N` when the release has several discs.
    public var discFolderName: String?
    /// An album folder already in the rip location that this disc joins (OUT7).
    public var existingAlbumFolder: URL?
    /// A folder to move to the Trash when the rip is moved into place.
    public var replacing: URL?

    public static let workingPrefix = ".bin-unfinished-"

    /// The album folder in `root` with this name, with or without the
    /// suspect suffix.
    public static func findAlbumFolder(in root: URL, named name: String) -> URL? {
        let fm = FileManager.default
        for candidate in [name, name + Naming.suspectSuffix] {
            let u = root.appendingPathComponent(candidate)
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: u.path, isDirectory: &isDir), isDir.boolValue { return u }
        }
        return nil
    }

    /// Decides where the rip goes. Never overwrites (OUT11).
    public static func plan(root: URL, albumFolderName: String, disc: Int, discTotal: Int,
                            choice: ExistingAlbumChoice) throws -> Placement {
        let fm = FileManager.default
        var p = Placement(root: root, albumFolderName: albumFolderName,
                          discFolderName: discTotal > 1 ? Naming.discFolder(disc) : nil)
        let existing = findAlbumFolder(in: root, named: albumFolderName)
        guard let existing else { return p }

        if let discName = p.discFolderName {
            let discURL = existing.appendingPathComponent(discName)
            if !fm.fileExists(atPath: discURL.path) {
                p.existingAlbumFolder = existing      // OUT7: add this disc
                return p
            }
            switch choice {
            case .ask:
                throw PlacementError(description: "\(existing.lastPathComponent)/\(discName) already exists. Pass --keep-both to rip beside it, or --replace to move the old one to the Trash.")
            case .replace:
                p.existingAlbumFolder = existing
                p.replacing = discURL
                return p
            case .keepBoth:
                p.existingAlbumFolder = existing
                p.discFolderName = numbered(discName, in: existing)
                return p
            }
        }
        switch choice {
        case .ask:
            throw PlacementError(description: "\(existing.lastPathComponent) already exists. Pass --keep-both to rip beside it, or --replace to move the old one to the Trash.")
        case .replace:
            p.replacing = existing
        case .keepBoth:
            p.albumFolderName = numbered(albumFolderName, in: root, alsoAvoidingSuffix: Naming.suspectSuffix)
        }
        return p
    }

    /// "Name 2", "Name 3", ... the first that isn't taken.
    static func numbered(_ name: String, in dir: URL, alsoAvoidingSuffix suffix: String = "") -> String {
        let fm = FileManager.default
        var n = 2
        while true {
            let candidate = "\(name) \(n)"
            let taken = fm.fileExists(atPath: dir.appendingPathComponent(candidate).path)
                || (!suffix.isEmpty && fm.fileExists(atPath: dir.appendingPathComponent(candidate + suffix).path))
            if !taken { return candidate }
            n += 1
        }
    }
}

/// The hidden folder a rip is written into.
public final class WorkingFolder: @unchecked Sendable {
    public let url: URL
    public let placement: Placement

    /// Where the tracks, cue sheet and log go inside the working folder.
    public var discURL: URL {
        placement.discFolderName.map { url.appendingPathComponent($0) } ?? url
    }

    public init(placement: Placement) throws {
        self.placement = placement
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        url = placement.root.appendingPathComponent(Placement.workingPrefix + f.string(from: Date()) + "-" + String(UUID().uuidString.prefix(4)))
        let fm = FileManager.default
        try fm.createDirectory(at: url, withIntermediateDirectories: false)
        if let d = placement.discFolderName {
            try fm.createDirectory(at: url.appendingPathComponent(d), withIntermediateDirectories: false)
        }
    }

    /// Every unfinished rip left in a rip location (cancelled, crashed).
    public static func unfinished(in root: URL) -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [])) ?? []
        return items.filter { $0.lastPathComponent.hasPrefix(Placement.workingPrefix) }.sorted { $0.path < $1.path }
    }

    /// Flushes every file to the disk itself (F_FULLFSYNC), then the folders.
    public func flush() throws {
        let fm = FileManager.default
        var paths: [String] = []
        if let e = fm.enumerator(atPath: url.path) {
            for case let rel as String in e { paths.append(url.appendingPathComponent(rel).path) }
        }
        paths.append(url.path)
        for p in paths {
            let fd = open(p, O_RDONLY)
            if fd < 0 { throw PlacementError(description: "Can't open \(p) to flush it.") }
            defer { close(fd) }
            if fcntl(fd, F_FULLFSYNC) != 0 && fsync(fd) != 0 {
                throw PlacementError(description: "Couldn't flush \(p) to disk.")
            }
        }
    }

    /// Moves the finished rip into place and returns the album folder.
    /// `suspect` decides the album folder's name (OUT9); for a disc that
    /// joins an album, the album is suspect if this disc or one already
    /// there is.
    @discardableResult
    public func moveIntoPlace(suspect: Bool, coverFileName: String = Naming.coverFileName) throws -> URL {
        try flush()
        let fm = FileManager.default
        let root = placement.root
        if let old = placement.replacing {
            try fm.trashItem(at: old, resultingItemURL: nil)
        }
        if let album = placement.existingAlbumFolder, let disc = placement.discFolderName {
            try fm.moveItem(at: url.appendingPathComponent(disc), to: album.appendingPathComponent(disc))
            let cover = url.appendingPathComponent(coverFileName)
            let albumCover = album.appendingPathComponent(coverFileName)
            if fm.fileExists(atPath: cover.path) && !fm.fileExists(atPath: albumCover.path) {
                try fm.moveItem(at: cover, to: albumCover)
            }
            try fm.removeItem(at: url)
            let albumSuspect = suspect || AlbumState.anyDiscSuspect(album)
            return try AlbumState.setSuspect(album, albumSuspect)
        }
        let name = placement.albumFolderName + (suspect ? Naming.suspectSuffix : "")
        let dest = root.appendingPathComponent(name)
        if fm.fileExists(atPath: dest.path) {
            throw PlacementError(description: "\(dest.lastPathComponent) appeared in the rip location during the rip; the rip is kept in \(url.lastPathComponent).")
        }
        try fm.moveItem(at: url, to: dest)
        return dest
    }
}

/// The suspect mark on an album folder (OUT9), kept in step with the logs.
public enum AlbumState {
    /// Logs directly in the album folder or in its `Disc N` folders.
    public static func logs(in album: URL) -> [URL] {
        let fm = FileManager.default
        var dirs = [album]
        let items = (try? fm.contentsOfDirectory(at: album, includingPropertiesForKeys: nil)) ?? []
        dirs += items.filter { Naming.isDiscFolder($0.lastPathComponent) }
        return dirs.flatMap { d in
            ((try? fm.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "log" }
        }
    }

    public static func anyDiscSuspect(_ album: URL) -> Bool {
        logs(in: album).contains { log in
            guard let text = try? String(contentsOf: log, encoding: .utf8) else { return false }
            return RipSummary.latestOutcomes(inLog: text).values.contains { $0.outcome == .suspect }
        }
    }

    /// Renames the album folder to carry the suspect suffix or not.
    @discardableResult
    public static func setSuspect(_ album: URL, _ suspect: Bool) throws -> URL {
        let name = album.lastPathComponent
        let base = Naming.withoutSuspectSuffix(name)
        let wanted = base + (suspect ? Naming.suspectSuffix : "")
        if wanted == name { return album }
        let dest = album.deletingLastPathComponent().appendingPathComponent(wanted)
        if FileManager.default.fileExists(atPath: dest.path) {
            throw PlacementError(description: "Can't rename \(name) to \(wanted): that folder exists.")
        }
        try FileManager.default.moveItem(at: album, to: dest)
        return dest
    }
}
