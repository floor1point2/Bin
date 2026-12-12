// What the window draws in each track's row of cells and in the instrument's
// one row for the whole disc (PRD B6, B7 as decided 2026-12-11): read cells
// lit, grey where sectors needed re-reads, red where the drive gave up. Kept
// here, not in the app, so it is tested with the engine.

import Foundation

public enum CellState: Int, Comparable, Sendable {
    case unread = 0
    case read = 1
    case reRead = 2
    case failed = 3
    public static func < (a: CellState, b: CellState) -> Bool { a.rawValue < b.rawValue }
}

/// One track's reads: how far the copy has got, and where in the track
/// re-reads and failures happened (as fractions of the track).
public struct TrackReadMap: Equatable, Sendable {
    public var total: Int64
    public var done: Int64 = 0
    public var reReads: [Double] = []
    public var failures: [Double] = []
    /// Counts so far in each pass, to turn running totals into marks.
    var lastReReads: [ReadPass: Int] = [:]
    var lastFailures: [ReadPass: Int] = [:]
    var lastDone: [ReadPass: Int64] = [:]

    public init(total: Int64) { self.total = total }

    public var fraction: Double { total > 0 ? min(1, Double(done) / Double(total)) : 0 }
    public var reReadCount: Int { reReads.count }
    public var failureCount: Int { failures.count }

    /// Takes one block's progress. The copy moves the read position; a
    /// second read only adds marks. New re-reads and failures are placed in
    /// the block that reported them: cdparanoia reads ahead, so a mark can
    /// sit a block or two from the sector it came from.
    public mutating func apply(_ p: ReadProgress) {
        if p.total > 0 { total = p.total }
        let from = lastDone[p.pass] ?? 0
        let at = total > 0 ? (Double(from) + Double(p.done - from) / 2) / Double(total) : 0
        if p.done < from { // a pass started again
            lastReReads[p.pass] = 0
            lastFailures[p.pass] = 0
        }
        let newRe = p.reReads - (lastReReads[p.pass] ?? 0)
        let newFail = p.failures - (lastFailures[p.pass] ?? 0)
        if newRe > 0 { reReads += Array(repeating: at, count: newRe) }
        if newFail > 0 { failures += Array(repeating: at, count: newFail) }
        lastReReads[p.pass] = p.reReads
        lastFailures[p.pass] = p.failures
        lastDone[p.pass] = p.done
        if p.pass == .copy { done = max(done, p.done) }
    }

    /// Starts the track again (a re-rip): its marks go; the old copy stays
    /// until the new one is read.
    public mutating func restart() {
        done = 0; reReads = []; failures = []
        lastReReads = [:]; lastFailures = [:]; lastDone = [:]
    }

    /// The state of cell `i` of `count`, covering [i/count, (i+1)/count).
    public func cell(_ i: Int, of count: Int) -> CellState {
        cellState(lo: Double(i) / Double(count), hi: Double(i + 1) / Double(count))
    }

    func cellState(lo: Double, hi: Double) -> CellState {
        func any(_ xs: [Double]) -> Bool { xs.contains { $0 >= lo && ($0 < hi || (hi >= 1 && $0 <= 1)) } }
        if any(failures) { return .failed }
        if any(reReads) { return .reRead }
        return fraction >= (lo + hi) / 2 - 1e-9 && done > 0 ? .read : .unread
    }

    public func cells(_ count: Int) -> [CellState] { (0..<max(0, count)).map { cell($0, of: count) } }
}

/// The disc as one row: each track's share in proportion to its length.
public struct DiscReadMap: Equatable, Sendable {
    public var tracks: [Int: TrackReadMap]
    public var order: [Int]

    public init(lengths: [Int: Int64]) {
        order = lengths.keys.sorted()
        tracks = lengths.mapValues { TrackReadMap(total: $0) }
    }

    public var total: Int64 { order.reduce(0) { $0 + (tracks[$1]?.total ?? 0) } }
    public var done: Int64 { order.reduce(0) { $0 + (tracks[$1]?.done ?? 0) } }
    public var reReadCount: Int { tracks.values.reduce(0) { $0 + $1.reReadCount } }
    public var failureCount: Int { tracks.values.reduce(0) { $0 + $1.failureCount } }

    public mutating func apply(_ p: ReadProgress) { tracks[p.track]?.apply(p) }

    public func cells(_ count: Int) -> [CellState] {
        let total = Double(self.total)
        guard total > 0, count > 0 else { return Array(repeating: .unread, count: max(0, count)) }
        // A cell shared by two tracks is read only when both parts are; a
        // re-read or failure in either part shows.
        var marks = Array(repeating: CellState.unread, count: count)
        var allRead = Array(repeating: true, count: count)
        var start = 0.0
        for n in order {
            guard let t = tracks[n], t.total > 0 else { continue }
            let len = Double(t.total)
            for i in 0..<count {
                let lo = Double(i) / Double(count) * total, hi = Double(i + 1) / Double(count) * total
                let a = max(lo, start), b = min(hi, start + len)
                guard b > a else { continue }
                let s = t.cellState(lo: (a - start) / len, hi: (b - start) / len)
                if s >= .reRead { marks[i] = max(marks[i], s) }
                if s == .unread { allRead[i] = false }
            }
            start += len
        }
        return (0..<count).map { marks[$0] >= .reRead ? marks[$0] : (allRead[$0] ? .read : .unread) }
    }
}
