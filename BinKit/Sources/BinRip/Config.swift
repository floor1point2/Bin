import Foundation

/// Bin's one stored setting for now: the rip location (OUT1).
public struct Config: Codable, Equatable, Sendable {
    public var ripLocation: String?
    public var ejectWhenDone: Bool?

    public init() {}

    public static var defaultRipLocation: String { NSHomeDirectory() + "/Music/Bin" }
    public var effectiveRipLocation: String { ripLocation ?? Config.defaultRipLocation }
    public var effectiveEject: Bool { ejectWhenDone ?? true }

    public static var defaultFile: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Bin/config.json")
    }

    public static func load(from url: URL = defaultFile) -> Config {
        guard let d = try? Data(contentsOf: url), let c = try? JSONDecoder().decode(Config.self, from: d) else { return Config() }
        return c
    }

    public func save(to url: URL = defaultFile) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(self).write(to: url, options: .atomic)
    }
}

public enum RipLocation {
    /// The music library is read by Cue and is never a rip location (PRD:
    /// "Bin doesn't rip straight to the library").
    public static let forbiddenPrefixes = ["/Volumes/Roon"]

    public struct Problem: Error, CustomStringConvertible { public let description: String }

    /// OUT1: the location exists (or can be made), is writable, and isn't the library.
    public static func check(_ path: String) throws -> URL {
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
        for p in forbiddenPrefixes where url.path == p || url.path.hasPrefix(p + "/") {
            throw Problem(description: "\(url.path) is in the music library; Bin rips somewhere else and the library is never written to.")
        }
        let fm = FileManager.default
        var isDir: ObjCBool = false
        if !fm.fileExists(atPath: url.path, isDirectory: &isDir) {
            do { try fm.createDirectory(at: url, withIntermediateDirectories: true) }
            catch { throw Problem(description: "The rip location \(url.path) doesn't exist and can't be created: \(error.localizedDescription)") }
        } else if !isDir.boolValue {
            throw Problem(description: "The rip location \(url.path) is a file, not a folder.")
        }
        if !fm.isWritableFile(atPath: url.path) {
            throw Problem(description: "The rip location \(url.path) isn't writable.")
        }
        return url
    }

    /// OUT2: room for the whole disc uncompressed. Returns the shortfall in
    /// bytes, or nil when there is room.
    public static func shortfall(at url: URL, needed: Int64) -> Int64? {
        guard let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]) else { return nil }
        let free = v.volumeAvailableCapacityForImportantUsage ?? Int64(v.volumeAvailableCapacity ?? Int.max)
        return free >= needed ? nil : needed - free
    }
}
