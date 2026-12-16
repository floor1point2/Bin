// The drive's calibration (PRD DR2): every value that decides how this one
// drive is read lives here, with the date and evidence that set it. There
// are no ripping preferences; changing the drive means changing this file
// (DR6).

import Foundation

public enum Bin {
    /// Bin's version, as the log and the ENCODER tag give it.
    public static let version = "0.0.2"
    public static let xldCoreRevision = "r663"
    public static var encoderTag: String { "Bin \(version) (X Lossless Decoder \(xldCoreRevision) core)" }
}

public struct DriveIdentity: Equatable, Sendable, CustomStringConvertible {
    public var vendor: String
    public var product: String
    public var revision: String
    public init(vendor: String, product: String, revision: String) {
        self.vendor = vendor; self.product = product; self.revision = revision
    }
    /// As XLD's log names a drive: "Apple SuperDrive (revision 2.03)".
    public var description: String { "\(vendor) \(product) (revision \(revision))" }

    /// Same drive, ignoring case and runs of spaces (INQUIRY strings are
    /// space-padded; "DVDRW  GX50N" has two).
    public func matches(_ other: DriveIdentity) -> Bool {
        func n(_ s: String) -> String {
            s.lowercased().split(whereSeparator: { $0 == " " }).joined(separator: " ")
        }
        return n(vendor) == n(other.vendor) && n(product) == n(other.product) && n(revision) == n(other.revision)
    }
}

public enum DriveConstants {
    /// DR1. The enclosure, as macOS reads it (IOKit "Device
    /// Characteristics"), and as stock XLD 20250302 names it in its log
    /// ("Apple SuperDrive (revision 2.03)", 2026-12-11).
    public static let enclosure = DriveIdentity(vendor: "Apple", product: "SuperDrive", revision: "2.03")
    /// DR1. The mechanism inside, from its SCSI INQUIRY data. XLD r663's
    /// backend (XLDCDDABackend.c read_hw_info) reads this instead of the
    /// enclosure when the enclosure says "Apple SuperDrive" (2026-12-11).
    public static let mechanism = DriveIdentity(vendor: "HL-DT-ST", product: "DVDRW  GX50N", revision: "RR06")

    /// DR3. +6, settled 2026-12-11: the first test disc matched AccurateRip
    /// on all 12 tracks at +6 (v2, confidence 3/3) and matched stock XLD bit
    /// for bit; XLD's offset list gives "DVDRW  GX50N" +6.
    public static let readOffset: Int32 = 6
    /// DR2. XLD's default, used for the 2026-12-11 test rips.
    public static let retryCount: Int32 = 20
    /// DR2/DR4. cdparanoia mode ("CDParanoia III 10.2"), which XLD rates OK
    /// for a cache under 2,750 KB; XLD measured 41 KB on 2026-12-11.
    public static let ripperMode = "CDParanoia III 10.2"
    /// DR5. Off, XLD's default, untested on this unit (2026-12-11).
    public static let useC2Pointers = false
    /// DR2. XLD's default: the bridge never sets a read speed (2026-12-11).
    public static let readSpeed = "drive default"
    /// RP8/RP9. XLD's extraction mode 3, "Analyzed, Appended (except
    /// HTOA)", stock XLD's setting on this Mac (its log, 2026-12-11): each
    /// gap is appended to the previous track; audio before track 1 is not
    /// put in track 1.
    public static let includeHiddenTrackOneAudio = false
    /// RP12. FLAC level 8 with libFLAC's verify.
    public static let flacCompressionLevel: Int32 = 8
    public static let flacVerify = true
    /// RP2. Seconds to wait for the AccurateRip database.
    public static let accurateRipTimeout: Double = 30
}
