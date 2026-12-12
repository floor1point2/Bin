// Which drive is attached and whether a disc is in it, told by the system as it happens (PRD › The states of the
// window; T5): IOKit notifications for the drive, DiskArbitration for the disc, both on a background queue. Nothing
// polls, and nothing here touches the main thread except to hand over what changed.

import BinRip
import DiskArbitration
import Foundation
import IOKit
import IOKit.storage

final class DriveMonitor: @unchecked Sendable {
    /// The optical drives attached, as macOS names them (IOKit "Device Characteristics"; for the SuperDrive, the
    /// enclosure: DR1).
    var onDrives: (@MainActor ([DriveIdentity]) -> Void)?
    /// A disc appeared (its BSD device, "/dev/disk4") or went.
    var onDiscAppeared: (@MainActor (String) -> Void)?
    var onDiscDisappeared: (@MainActor (String) -> Void)?

    private let queue = DispatchQueue(label: "Bin.DriveMonitor")
    private var session: DASession?
    private var port: IONotificationPortRef?
    private var added: io_iterator_t = 0
    private var removed: io_iterator_t = 0

    func start() {
        queue.async { [self] in
            startDrives()
            startDiscs()
        }
    }

    // MARK: Drives (IOKit)

    private func startDrives() {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        self.port = port
        IONotificationPortSetDispatchQueue(port, queue)
        let me = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOServiceMatchingCallback = { context, iterator in
            guard let context else { return }
            let monitor = Unmanaged<DriveMonitor>.fromOpaque(context).takeUnretainedValue()
            DriveMonitor.drain(iterator)
            monitor.reportDrives()
        }
        IOServiceAddMatchingNotification(port, kIOFirstMatchNotification, IOServiceMatching("IOCDBlockStorageDevice"), callback, me, &added)
        IOServiceAddMatchingNotification(port, kIOTerminatedNotification, IOServiceMatching("IOCDBlockStorageDevice"), callback, me, &removed)
        DriveMonitor.drain(added)   // arms the notifications
        DriveMonitor.drain(removed)
        reportDrives()
    }

    private static func drain(_ iterator: io_iterator_t) {
        while case let obj = IOIteratorNext(iterator), obj != 0 { IOObjectRelease(obj) }
    }

    private func reportDrives() {
        let drives = DriveMonitor.attachedDrives()
        let handler = onDrives
        DispatchQueue.main.async { MainActor.assumeIsolated { handler?(drives) } }
    }

    static func attachedDrives() -> [DriveIdentity] {
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOCDBlockStorageDevice"), &iter) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iter) }
        var out: [DriveIdentity] = []
        while case let obj = IOIteratorNext(iter), obj != 0 {
            if let chars = IORegistryEntryCreateCFProperty(obj, "Device Characteristics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any] {
                func s(_ k: String) -> String { (chars[k] as? String ?? "").trimmingCharacters(in: .whitespaces) }
                out.append(DriveIdentity(vendor: s("Vendor Name"), product: s("Product Name"), revision: s("Product Revision Level")))
            }
            IOObjectRelease(obj)
        }
        return out
    }

    // MARK: Discs (DiskArbitration)

    private func startDiscs() {
        guard let session = DASessionCreate(kCFAllocatorDefault) else { return }
        self.session = session
        DASessionSetDispatchQueue(session, queue)
        let match: [String: Any] = [kDADiskDescriptionMediaKindKey as String: "IOCDMedia",
                                    kDADiskDescriptionMediaWholeKey as String: true]
        let me = Unmanaged.passUnretained(self).toOpaque()
        DARegisterDiskAppearedCallback(session, match as CFDictionary, { disk, context in
            guard let context, let bsd = DADiskGetBSDName(disk) else { return }
            let monitor = Unmanaged<DriveMonitor>.fromOpaque(context).takeUnretainedValue()
            let device = "/dev/" + String(cString: bsd)
            let handler = monitor.onDiscAppeared
            DispatchQueue.main.async { MainActor.assumeIsolated { handler?(device) } }
        }, me)
        DARegisterDiskDisappearedCallback(session, match as CFDictionary, { disk, context in
            guard let context, let bsd = DADiskGetBSDName(disk) else { return }
            let monitor = Unmanaged<DriveMonitor>.fromOpaque(context).takeUnretainedValue()
            let device = "/dev/" + String(cString: bsd)
            let handler = monitor.onDiscDisappeared
            DispatchQueue.main.async { MainActor.assumeIsolated { handler?(device) } }
        }, me)
    }
}
