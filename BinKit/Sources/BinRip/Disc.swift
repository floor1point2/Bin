// The disc in the drive, opened through XLD's backend, with the drive lock
// checked before anything is read (DR1).

import Foundation
import XLDCore
import BinMetadata
import BinNaming

public struct RipError: Error, CustomStringConvertible {
    public let description: String
    public init(_ d: String) { description = d }
}

public enum DriveLock {
    /// DR1. nil when the drive is the calibrated one; otherwise what to tell
    /// the user. Both names must match: the enclosure as macOS reads it and
    /// the mechanism as XLD's backend reads it.
    public static func refusal(enclosure: DriveIdentity?, mechanism: DriveIdentity) -> String? {
        let encOK = enclosure.map { $0.matches(DriveConstants.enclosure) } ?? false
        let mechOK = mechanism.matches(DriveConstants.mechanism)
        if encOK && mechOK { return nil }
        return """
        This isn't the drive Bin is calibrated for, so Bin won't rip with it.
          Found     : \(enclosure.map(\.description) ?? "(macOS gave no name)") / \(mechanism)
          Calibrated: \(DriveConstants.enclosure) / \(DriveConstants.mechanism)
        A different drive, or new firmware, needs its read offset measured and Bin's drive constants changed (PRD DR6).
        """
    }
}

public final class OpenDisc {
    public let device: String
    public let xld: BinXLDDisc
    public let tracks: [BinXLDTrack]
    public let enclosure: DriveIdentity?
    public let mechanism: DriveIdentity
    private var closed = false

    /// Unmounts the disc, opens it, checks the drive lock and reads the
    /// TOC with ISRCs, MCN and pregaps from the subchannel.
    public init(device: String, readSubchannel: Bool = true, enforceLock: Bool = true) throws {
        self.device = device
        enclosure = SystemDrive.enclosureIdentity(device: device)
        try SystemDrive.unmount(device)
        do {
            xld = try BinXLDDisc(device: device)
        } catch {
            SystemDrive.remount(device)
            throw error
        }
        mechanism = DriveIdentity(vendor: xld.vendor, product: xld.product, revision: xld.revision)
        if enforceLock, let refusal = DriveLock.refusal(enclosure: enclosure, mechanism: mechanism) {
            xld.close()
            SystemDrive.remount(device)
            throw RipError(refusal)
        }
        tracks = xld.readTracks(withSubchannel: readSubchannel)
        if tracks.isEmpty {
            xld.close()
            SystemDrive.remount(device)
            throw RipError("No tracks on the disc.")
        }
    }

    public var toc: DiscTOC {
        DiscTOC(tracks: tracks.map { DiscTOC.Track(number: Int($0.number), startSector: Int($0.index / 588), isAudio: $0.isAudio) },
                leadOutSector: Int(xld.totalFrames / 588))
    }
    public var audioTracks: [BinXLDTrack] { tracks.filter(\.isAudio) }
    /// Samples each audio track's rip reads: from INDEX 01 with the next
    /// track's gap appended, as the rip sequence reads it (RP8).
    public var ripLengths: [Int: Int64] {
        var out: [Int: Int64] = [:]
        for (i, t) in tracks.enumerated() where t.isAudio {
            out[Int(t.number)] = Ripper.span(of: i, in: tracks, includeHTOA: DriveConstants.includeHiddenTrackOneAudio).length
        }
        return out
    }
    public var accurateRipID: AccurateRipID { AccurateRipID(toc: toc) }
    public var musicBrainzDiscID: String { MusicBrainzDiscID.compute(toc) }

    /// CD-Text as album metadata (MD3).
    public var cdText: AlbumMetadata {
        let first = tracks.first
        var a = Tags.fromCDText(album: first?.cdTextAlbum, albumArtist: first?.cdTextAlbumArtist,
                                tracks: audioTracks.map { (Int($0.number), $0.cdTextTitle, $0.cdTextArtist) })
        a.discID = musicBrainzDiscID
        return a
    }

    public func close(eject: Bool) {
        guard !closed else { return }
        closed = true
        xld.close()
        if eject { if !SystemDrive.eject(device) { SystemDrive.remount(device) } }
        else { SystemDrive.remount(device) }
    }
    deinit { close(eject: false) }
}

public enum AlbumNames {
    /// The album folder's name for these fields (OUT3, OUT5, OUT12).
    public static func folder(_ a: AlbumMetadata) -> String {
        let artist = a.albumArtistForFolder.isEmpty ? a.albumArtist : a.albumArtistForFolder
        return Naming.fileSystemName(Naming.albumFolder(artist: artist, album: a.album, edition: a.edition, year: a.originalYear),
                                     maxBytes: Naming.albumFolderMaxBytes)
    }
}

public enum TimeFormat {
    /// mm:ss:ff, as XLD writes times.
    public static func msf(_ samples: Int64) -> String {
        let min = samples / 44100 / 60
        var f = samples - min * 44100 * 60
        let sec = f / 44100
        f -= sec * 44100
        return String(format: "%02lld:%02lld:%02lld", min, sec, f * 75 / 44100)
    }
}
