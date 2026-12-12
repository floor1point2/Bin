// Everything that touches the drive or waits on the network runs on one thread of its own, in order (T5): the
// main thread never blocks on the drive, MusicBrainz or the filesystem. A thread, not a dispatch queue, because
// XLD's AccurateRip fetch runs the current thread's run loop until the database answers, as it did on XLD's own.

import BinRip
import Foundation
import XLDCore

final class DriveWorker: Thread, @unchecked Sendable {
    private let condition = NSCondition()
    private var jobs: [@Sendable () -> Void] = []

    override init() {
        super.init()
        name = "Bin drive"
        qualityOfService = .userInitiated
        start()
    }

    func async(_ job: @escaping @Sendable () -> Void) {
        condition.lock()
        jobs.append(job)
        condition.signal()
        condition.unlock()
    }

    override func main() {
        while true {
            condition.lock()
            while jobs.isEmpty { condition.wait() }
            let job = jobs.removeFirst()
            condition.unlock()
            autoreleasepool { job() }
        }
    }
}

/// The disc open through XLD, touched only on the drive thread.
final class DiscHandle: @unchecked Sendable {
    var disc: OpenDisc?

    func close(eject: Bool) {
        disc?.close(eject: eject)
        disc = nil
    }
}

/// Runs `body` on the main actor, in order with everything else sent this way.
func onMain(_ body: @escaping @MainActor @Sendable () -> Void) {
    DispatchQueue.main.async { MainActor.assumeIsolated { body() } }
}

/// The rip sequence's reports, handed to the model on the main thread.
final class AppReporter: RipReporter, @unchecked Sendable {
    let onRead: @MainActor @Sendable (ReadProgress) -> Void
    let onTrackRead: @MainActor @Sendable (TrackReadResult) -> Void
    let onLine: @MainActor @Sendable (String) -> Void

    init(onRead: @escaping @MainActor @Sendable (ReadProgress) -> Void,
         onTrackRead: @escaping @MainActor @Sendable (TrackReadResult) -> Void,
         onLine: @escaping @MainActor @Sendable (String) -> Void) {
        self.onRead = onRead
        self.onTrackRead = onTrackRead
        self.onLine = onLine
    }

    func say(_ line: String) { let f = onLine; onMain { f(line) } }
    func progress(track: Int, pass: String, fraction: Double) {}
    func endProgress() {}
    func read(_ progress: ReadProgress) { let f = onRead; onMain { f(progress) } }
    func trackRead(_ result: TrackReadResult) { let f = onTrackRead; onMain { f(result) } }
}
