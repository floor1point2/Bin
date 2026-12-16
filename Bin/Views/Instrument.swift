// The instrument (PRD B6, B9): a panel in the register of Cue's player bar, the same height and rows in every
// state. One row of cells for the whole disc, one telemetry line in VT323 capitals with middle dots, and the
// state's buttons at the right: Rip, Cancel, Use This Release, Show in Finder, Re-rip.

import BinRip
import SwiftUI

struct Instrument: View {
    @Environment(RipModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 12) {
                PixelCells(states: discCells, label: "Disc read", spokenValue: spokenProgress)
                    .frame(maxWidth: cellsWidth)
                line
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(EdgeInsets(top: 12, leading: 24, bottom: 12, trailing: 16))
        .frame(height: 96)
        .background(BinColor.bar)
        .overlay(alignment: .top) { Rectangle().fill(BinColor.instrumentEdge).frame(height: 1) }
    }

    /// The mockups' row: 598 points beside the buttons, longer where only the chip is there.
    private var cellsWidth: CGFloat {
        switch model.screen {
        case .noDrive, .noDisc, .wrongDrive: 718
        case .choosing: 526
        default: 598
        }
    }

    private func discCells(_ count: Int) -> [CellState] {
        switch model.screen {
        case .ripping, .done:
            let cells = model.map.cells(count)
            // Reduce Motion: the row moves in tenths, not block by block (B8).
            guard reduceMotion, model.screen == .ripping else { return cells }
            let lit = Int((Double(cells.filter { $0 != .unread }.count) / Double(count) * 10).rounded(.down)) * count / 10
            var shown = 0
            return cells.map { c in
                if c == .read { shown += 1; return shown <= lit ? .read : .unread }
                return c
            }
        default:
            return Array(repeating: .unread, count: count)
        }
    }

    private var spokenProgress: String {
        guard model.screen == .ripping || model.screen == .done, model.map.total > 0 else { return "nothing read" }
        var s = "\(Int(Double(model.map.done) / Double(model.map.total) * 100)) percent"
        if model.map.reReadCount > 0 { s += ", \(model.map.reReadCount) re-read\(model.map.reReadCount == 1 ? "" : "s")" }
        if model.map.failureCount > 0 { s += ", \(model.map.failureCount) failed sector\(model.map.failureCount == 1 ? "" : "s")" }
        return s
    }

    // MARK: The line

    @ViewBuilder private var line: some View {
        switch model.screen {
        case .noDrive:
            Text("No drive · — · --:--").terminal(17, BinColor.dim)
        case .noDisc:
            Text("No disc · — · --:--").terminal(17, BinColor.dim)
        case .wrongDrive:
            Text("Drive not calibrated · — · --:--").terminal(17, BinColor.failureText)
        case .reading, .choosing, .ready:
            Text(model.discLine.isEmpty ? "—" : model.discLine).terminal(17, BinColor.soft).lineLimit(1)
        case .ripping:
            Text(rippingLine).terminal(17, BinColor.soft).lineLimit(1)
                .accessibilityAddTraits(.updatesFrequently)
        case .done:
            let s = DoneSummary(model: model)
            HStack(spacing: 10) {
                OutcomeBadge(outcome: s.outcome)
                Text(doneLine(s)).terminal(17, s.outcome == .suspect ? BinColor.failureText : BinColor.soft).lineLimit(1)
            }
        }
    }

    private var rippingLine: String {
        guard let n = model.currentTrack, let t = model.map.tracks[n] else {
            return model.stage.isEmpty ? "Ripping" : model.stage
        }
        var parts = ["Track \(trackNumber(n))"]
        if model.currentPass == .secondRead { parts.append("second read") }
        parts.append("\(clock(samples: model.currentDone)) / \(clock(samples: t.total))")
        parts.append(model.speed > 0 ? String(format: "%.1f×", model.speed) : "—")
        parts.append("\(model.reReads) re-read\(model.reReads == 1 ? "" : "s")")
        if let left = model.timeLeft, model.reripping == nil { parts.append("\(clock(left)) left") }
        return parts.joined(separator: " · ")
    }

    private func doneLine(_ s: DoneSummary) -> String {
        if model.returning { return "Reading the disc" }
        if let n = model.pendingRerip { return "Insert the disc again to re-rip track \(trackNumber(n))" }
        if let r = model.lastRerip, !r.replaced {
            return "Track \(trackNumber(r.number)) · re-rip \(r.new.outcome) · earlier rip kept"
        }
        return s.line
    }

    // MARK: Buttons

    @ViewBuilder private var trailing: some View {
        switch model.screen {
        case .noDrive, .noDisc, .wrongDrive:
            RipToChip(path: abbreviated(model.ripLocation)) { model.chooseRipLocation() }
        case .reading where model.canSkipLookup:
            // MusicBrainz can take a minute when it is busy: the disc can be ripped without waiting for it.
            Button("Enter by Hand") { model.enterByHand() }
                .buttonStyle(CapsuleButtonStyle())
                .help("Don't wait for MusicBrainz: type the fields and rip")
            RipButton { model.rip() }
                .disabled(true)
        case .reading, .ready:
            RipToChip(path: abbreviated(model.ripLocation)) { model.chooseRipLocation() }
            RipButton { model.rip() }
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canRip)
                .help("Rip the disc (Return)")
        case .choosing:
            Button("Enter by Hand") { model.enterByHand() }
                .buttonStyle(CapsuleButtonStyle())
            Button("Use This Release") { model.useChosenRelease() }
                .buttonStyle(CapsuleButtonStyle(prominent: true))
                .keyboardShortcut(.defaultAction)
        case .ripping:
            Button("Cancel") { model.cancel() }
                .buttonStyle(CapsuleButtonStyle())
                .help("Stop the rip; nothing is put under the album's name (⌘.)")
        case .done:
            let suspects = model.suspectTracks
            if let n = suspects.first {
                // Both, always: the folder as a glyph so the line beside it keeps its room.
                Button { model.showInFinder() } label: { Glyph(.folder, pixel: 2) }
                    .buttonStyle(CapsuleButtonStyle())
                    .help("Show the album in Finder (⇧⌘R)")
                    .accessibilityLabel("Show in Finder")
                if suspects.count > 1 {
                    Button("Re-rip \(suspects.count) Tracks") { model.reripSuspects() }
                        .buttonStyle(CapsuleButtonStyle(prominent: true))
                        .disabled(model.returning)
                        .help("Read tracks \(suspects.map { trackNumber($0) }.joined(separator: ", ")) again, one after another; the better rip of each is kept")
                } else {
                    Button("Re-rip Track \(trackNumber(n))") { model.rerip(n) }
                        .buttonStyle(CapsuleButtonStyle(prominent: true))
                        .disabled(model.returning)
                        .help("Read track \(n) again; the better rip is kept (RP7)")
                }
            } else {
                Button("Show in Finder") { model.showInFinder() }
                    .buttonStyle(CapsuleButtonStyle())
            }
        }
    }
}
