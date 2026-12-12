import Testing
@testable import BinRip

/// The cells each track row and the instrument draw (PRD B6, B7).
@Suite struct ReadMaps {
    func p(_ done: Int64, _ total: Int64, re: Int = 0, fail: Int = 0, pass: ReadPass = .copy, track: Int = 1) -> ReadProgress {
        ReadProgress(track: track, pass: pass, done: done, total: total, reReads: re, failures: fail)
    }

    @Test func unreadUntilRead() {
        let m = TrackReadMap(total: 1000)
        #expect(m.cells(10) == Array(repeating: .unread, count: 10))
    }

    @Test func halfReadLightsHalf() {
        var m = TrackReadMap(total: 1000)
        m.apply(p(500, 1000))
        #expect(m.cells(10) == Array(repeating: .read, count: 5) + Array(repeating: .unread, count: 5))
        m.apply(p(1000, 1000))
        #expect(m.cells(26).allSatisfy { $0 == .read })
    }

    @Test func reReadsAndFailuresLandInTheirBlock() {
        var m = TrackReadMap(total: 1000)
        m.apply(p(200, 1000))
        m.apply(p(300, 1000, re: 2))          // block 200-300: two re-reads
        m.apply(p(700, 1000, re: 2, fail: 1)) // block 300-700: one failure, at 0.5
        m.apply(p(1000, 1000, re: 2, fail: 1))
        let c = m.cells(10)
        #expect(c[2] == .reRead)
        #expect(c[5] == .failed)
        #expect(c[0] == .read && c[9] == .read)
        #expect(m.reReadCount == 2 && m.failureCount == 1)
    }

    @Test func secondReadAddsMarksWithoutMovingTheCopy() {
        var m = TrackReadMap(total: 1000)
        m.apply(p(1000, 1000))
        m.apply(p(100, 1000, pass: .secondRead))
        m.apply(p(200, 1000, fail: 3, pass: .secondRead))
        #expect(m.done == 1000)
        #expect(m.failureCount == 3)
        #expect(m.cells(10)[1] == .failed)
    }

    @Test func discRowFollowsTracksInProportion() {
        var d = DiscReadMap(lengths: [1: 300, 2: 700])
        d.apply(p(300, 300, track: 1))
        let c = d.cells(10)
        #expect(c[0...2].allSatisfy { $0 == .read })
        #expect(c[3...].allSatisfy { $0 == .unread })
        d.apply(p(700, 700, fail: 1, track: 2))
        #expect(d.cells(10).filter { $0 == .failed }.count == 1)
        #expect(d.done == d.total)
    }

    @Test func aCellSharedByTwoTracksIsReadOnlyWhenBothAre() {
        var d = DiscReadMap(lengths: [1: 250, 2: 750])
        d.apply(p(250, 250, track: 1))
        // Cell 2 of 10 covers 200-300: track 1's end and track 2's start.
        #expect(d.cells(10)[2] == .unread)
        d.apply(p(100, 750, track: 2))
        #expect(d.cells(10)[2] == .read)
    }
}
