import Foundation
import CommonCrypto

/// MusicBrainz disc ID and TOC string (MD1), as libdiscid computes them:
/// https://musicbrainz.org/doc/Disc_ID_Calculation
public enum MusicBrainzDiscID {

    /// The audio session MusicBrainz identifies: on an enhanced CD (data
    /// track last) the data track is left out and the lead-out is moved to
    /// 11,400 sectors before it.
    static func audioSession(_ toc: DiscTOC) -> (first: Int, last: Int, leadOut: Int, offsets: [Int]) {
        var tracks = toc.tracks
        var leadOut = toc.leadOutSector
        if let lastTrack = tracks.last, !lastTrack.isAudio, tracks.count > 1 {
            leadOut = lastTrack.startSector - 11400
            tracks.removeLast()
        }
        let offsets = tracks.map { $0.startSector + 150 }
        return (tracks.first?.number ?? 1, tracks.last?.number ?? 1, leadOut + 150, offsets)
    }

    public static func compute(_ toc: DiscTOC) -> String {
        let s = audioSession(toc)
        var text = String(format: "%02X%02X", s.first, s.last)
        text += String(format: "%08X", s.leadOut)
        for i in 0..<99 {
            text += String(format: "%08X", i < s.offsets.count ? s.offsets[i] : 0)
        }
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA1_DIGEST_LENGTH))
        let bytes = Array(text.utf8)
        CC_SHA1(bytes, CC_LONG(bytes.count), &digest)
        return Data(digest).base64EncodedString()
            .replacingOccurrences(of: "+", with: ".")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "-")
    }

    /// The `toc` parameter for a fuzzy lookup: first, last, lead-out, offsets.
    public static func tocString(_ toc: DiscTOC) -> String {
        let s = audioSession(toc)
        return ([s.first, s.last, s.leadOut] + s.offsets).map(String.init).joined(separator: "+")
    }
}
