import Foundation
import BinMetadata

/// The AccurateRip disc ID and database URL. Ported line for line from
/// XLD r663 XLDCueParser -accurateRipData, with every track enabled.
public struct AccurateRipID: Equatable, Sendable {
    public var discID1: UInt32
    public var discID2: UInt32
    public var cddbID: UInt32
    public var audioTrackCount: Int

    public init(toc: DiscTOC) {
        var d1: UInt32 = 0, d2: UInt32 = 0, cddb: UInt32 = 0
        let total = toc.tracks.count
        var audio = total
        if let last = toc.tracks.last, !last.isAudio { audio -= 1 }
        for (i, t) in toc.tracks.enumerated() {
            let off = UInt32(t.startSector)
            if i < audio {
                d1 &+= off
                d2 &+= (off != 0 ? off : 1) &* UInt32(i + 1)
            }
            var r: UInt32 = 0
            var n = off / 75 + 2
            while n > 0 { r += n % 10; n /= 10 }
            cddb &+= r
        }
        let leadOut = UInt32(toc.leadOutSector)
        d1 &+= leadOut
        d2 &+= leadOut &* UInt32(audio + 1)
        let firstSeconds = UInt32((toc.tracks.first?.startSector ?? 0) / 75)
        cddb = ((cddb % 255) << 24) | ((leadOut / 75 - firstSeconds) << 8) | UInt32(total)
        discID1 = d1; discID2 = d2; cddbID = cddb; audioTrackCount = audio
    }

    /// As XLD's log prints it: "000efdf1-008e06b1-9707e70c".
    public var string: String { String(format: "%08x-%08x-%08x", discID1, discID2, cddbID) }

    public var url: URL {
        URL(string: String(format: "http://www.accuraterip.com/accuraterip/%01x/%01x/%01x/dBAR-%03d-%08x-%08x-%08x.bin",
                           discID1 & 0xF, discID1 >> 4 & 0xF, discID1 >> 8 & 0xF,
                           audioTrackCount, discID1, discID2, cddbID))!
    }
}
