import Foundation
import IOKit
import IOKit.storage
import IOKit.pwr_mgt

public enum SystemDrive {
    /// BSD names of the optical media present (IOCDMedia).
    public static func cdMediaDevices() -> [String] {
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(kIOCDMediaClass), &iter) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iter) }
        var out: [String] = []
        while case let obj = IOIteratorNext(iter), obj != 0 {
            if let name = IORegistryEntryCreateCFProperty(obj, kIOBSDNameKey as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String {
                out.append("/dev/" + name)
            }
            IOObjectRelease(obj)
        }
        return out
    }

    /// The drive as macOS names it (IOKit "Device Characteristics" above
    /// the disc's media object): for this drive, the enclosure.
    public static func enclosureIdentity(device: String) -> DriveIdentity? {
        let bsd = (device as NSString).lastPathComponent
        let media = IOServiceGetMatchingService(kIOMainPortDefault, IOBSDNameMatching(kIOMainPortDefault, 0, bsd))
        guard media != 0 else { return nil }
        defer { IOObjectRelease(media) }
        let opts = IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)
        guard let chars = IORegistryEntrySearchCFProperty(media, kIOServicePlane, "Device Characteristics" as CFString,
                                                          kCFAllocatorDefault, opts) as? [String: Any] else { return nil }
        func s(_ k: String) -> String { (chars[k] as? String ?? "").trimmingCharacters(in: .whitespaces) }
        return DriveIdentity(vendor: s("Vendor Name"), product: s("Product Name"), revision: s("Product Revision Level"))
    }

    @discardableResult
    public static func run(_ path: String, _ args: [String]) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (-1, "\(error)") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    /// XLD unmounts the disc before reading it (XLDOpticalDriveManager) so
    /// nothing else reads the drive during the rip.
    public static func unmount(_ device: String) throws {
        let (status, out) = run("/usr/sbin/diskutil", ["unmountDisk", device])
        if status != 0 { throw PlacementError(description: "Could not unmount \(device): \(out.trimmingCharacters(in: .whitespacesAndNewlines))") }
    }

    public static func remount(_ device: String) { run("/usr/sbin/diskutil", ["mountDisk", device]) }

    /// RP16.
    @discardableResult
    public static func eject(_ device: String) -> Bool { run("/usr/sbin/diskutil", ["eject", device]).0 == 0 }
}

/// RP16: keeps the Mac from sleeping while it lives.
public final class StayAwake {
    private var id: IOPMAssertionID = 0
    private var held = false

    public init(reason: String) {
        held = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                           IOPMAssertionLevel(kIOPMAssertionLevelOn), reason as CFString, &id) == kIOReturnSuccess
    }
    public func release() {
        if held { IOPMAssertionRelease(id); held = false }
    }
    deinit { release() }
}
