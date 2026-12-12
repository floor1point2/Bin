// Bin's controls on its own canvas (PRD B2-B6), from Cue's Controls.swift: the yellow capsule (Rip) and its
// outlined siblings, the outcome badge (Cue's verdict badge), the rip-location chip. Menus, sheets, alerts and
// Settings stay stock macOS (B5).

import BinRip
import SwiftUI

/// Capsule buttons: `prominent` is yellow with black text (Rip, Use This Release, Re-rip); the rest are outlined.
struct CapsuleButtonStyle: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .chromeLabel(12)
            .foregroundStyle(prominent ? Color.black : BinColor.bright)
            .padding(.horizontal, 16)
            .frame(height: 32)
            .background(Capsule().fill(prominent ? BinColor.accent : BinColor.raised))
            .overlay(Capsule().strokeBorder(prominent ? Color.clear : BinColor.buttonEdge, lineWidth: 1))
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
            .contentShape(Capsule())
    }
}

// MARK: The Rip button

/// Rip is the one button with an effect of its own (design/prototypes/rip-button-tear.html, C3, the user's pick
/// 2026-12-11): hovering starts a tear at the top edge, pressing runs it to the bottom and slips the halves,
/// and letting go parts them while three pixels drop out of the seam. Everything moves in whole points and
/// plays once (V7); under Reduce Motion only the still tear is drawn and the rip starts at once.
struct RipButton: View {
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fired = 0
    @State private var busy = false

    var body: some View {
        Button("Rip") {
            guard !busy else { return }
            if reduceMotion { action(); return }
            busy = true
            fired += 1
            Task {
                try? await Task.sleep(for: .milliseconds(TearBody<Text>.partingMs))
                action()
                busy = false
            }
        }
        .buttonStyle(TearButtonStyle(fired: fired))
    }
}

private struct TearButtonStyle: ButtonStyle {
    let fired: Int
    func makeBody(configuration: Configuration) -> some View {
        TearBody(label: configuration.label, pressed: configuration.isPressed, fired: fired)
    }
}

/// The seam, as offsets from the button's middle at each height of the 32-point capsule.
private let tearSeam: [(dx: CGFloat, y: CGFloat)] = [
    (1, 0), (1, 4), (-1, 4), (-1, 9), (2, 9), (2, 14), (-2, 14), (-2, 19), (1, 19), (1, 24), (-1, 24), (-1, 28),
    (0, 28), (0, 32),
]

/// One side of the capsule up to the seam.
private struct TearSide: Shape {
    let left: Bool
    func path(in r: CGRect) -> Path {
        var p = Path()
        let edge = left ? r.minX - 8 : r.maxX + 8
        p.move(to: CGPoint(x: edge, y: r.minY))
        for s in tearSeam { p.addLine(to: CGPoint(x: r.midX + s.dx, y: r.minY + s.y)) }
        p.addLine(to: CGPoint(x: edge, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// The tear itself: a strip two points wide along the seam, shown from the top edge down to `depth`.
private struct TearGap: Shape {
    let depth: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path()
        for (i, s) in tearSeam.enumerated() {
            let pt = CGPoint(x: r.midX + s.dx, y: r.minY + s.y)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        for s in tearSeam.reversed() { p.addLine(to: CGPoint(x: r.midX + s.dx + 2, y: r.minY + s.y)) }
        p.closeSubpath()
        return p.intersection(Path(CGRect(x: r.minX, y: r.minY, width: r.width, height: depth)))
    }
}

private struct TearBody<Label: View>: View {
    let label: Label
    let pressed: Bool
    let fired: Int

    /// How long the parting plays before the rip starts.
    static var partingMs: Int { 240 }

    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false
    @State private var depth: CGFloat = 0      // how far down the tear has run, in points
    @State private var part: CGFloat = 0       // how far each half has moved sideways
    @State private var fall = -1               // the crumbs' step, 0...5; -1 when there are none
    @State private var firing = false
    @State private var run: Task<Void, Never>?

    private var face: some View {
        label
            .chromeLabel(12)
            .foregroundStyle(Color.black)
            .padding(.horizontal, 16)
            .frame(height: 32)
            .background(Capsule().fill(BinColor.accent))
    }

    var body: some View {
        let lift: CGFloat = part == 0 ? 0 : (part >= 5 ? 2 : 1)
        face.hidden()
            .overlay {
                ZStack {
                    face.mask(TearSide(left: true)).offset(x: -part, y: lift)
                    face.mask(TearSide(left: false)).offset(x: part, y: -lift)
                    TearGap(depth: depth).fill(BinColor.bar)
                    if fall >= 0 { crumbs }
                }
            }
            .opacity(enabled ? 1 : 0.4)
            .contentShape(Capsule())
            .onHover { over in
                hovering = over
                guard enabled, !pressed, !firing else { return }
                if !over { settle() } else if reduceMotion { depth = 10 } else { step(depth: [3, 7, 10], every: 40) }
            }
            .onChange(of: pressed) { _, down in
                guard !firing else { return }
                if !down { settle() } else {
                    part = 1
                    if reduceMotion { depth = 32 } else { step(depth: [16, 21, 27, 32], every: 22) }
                }
            }
            .onChange(of: fired) { _, _ in fire() }
            .onDisappear { run?.cancel() }
    }

    /// Three single pixels of the button, dropping out of the seam.
    private var crumbs: some View {
        Canvas { ctx, size in
            let drift: [CGFloat] = [-3, 2, -1]
            let t = CGFloat(fall) / 5
            for i in 0..<3 {
                let x = size.width / 2 - 1 + CGFloat(i) * 2 + (drift[i] * t).rounded()
                let y = 8 + CGFloat(i) * 7 + (16 * t).rounded()
                ctx.fill(Path(CGRect(x: x, y: y, width: 2, height: 2)), with: .color(BinColor.accent))
            }
        }
        .frame(height: 56, alignment: .top)
        .frame(height: 32, alignment: .top)
        .allowsHitTesting(false)
    }

    /// Back to rest, or to the started tear while the pointer is still over the button.
    private func settle() {
        run?.cancel()
        part = 0
        fall = -1
        depth = hovering && enabled ? 10 : 0
    }

    private func step(depth values: [CGFloat], every ms: Int) {
        run?.cancel()
        run = Task {
            for v in values {
                try? await Task.sleep(for: .milliseconds(ms))
                if Task.isCancelled { return }
                depth = v
            }
        }
    }

    /// The parting: the halves jump apart in three steps while the crumbs fall in five. The rip starts when it
    /// ends, which replaces this button with Cancel; if it doesn't, the button mends.
    private func fire() {
        run?.cancel()
        firing = true
        depth = 32
        part = 1
        fall = 0
        run = Task {
            for (p, f) in [(3, 1), (5, 2), (7, 3), (7, 4), (7, 5)] as [(CGFloat, Int)] {
                try? await Task.sleep(for: .milliseconds(Self.partingMs / 5))
                if Task.isCancelled { return }
                part = p
                fall = f
            }
            try? await Task.sleep(for: .milliseconds(200))
            if Task.isCancelled { return }
            firing = false
            settle()
        }
    }
}

/// An outcome in words (V4, W1): ACCURATE lit in the accent, CONSISTENT as an outline, SUSPECT filled red. Never
/// by colour alone: the word is the badge.
struct OutcomeBadge: View {
    let outcome: Outcome

    var body: some View {
        let (fill, text, edge): (Color, Color, Color) = switch outcome {
        case .accurate: (BinColor.accent, .black, BinColor.accent)
        case .consistent: (.clear, BinColor.soft, BinColor.dim)
        case .suspect: (BinColor.failure, .black, BinColor.failure)
        }
        Text(outcome.description)
            .pixelLabel(9, text)
            .padding(.horizontal, 5)
            .frame(height: 16)
            .background(fill)
            .overlay(Rectangle().strokeBorder(edge, lineWidth: 1))
            .fixedSize()
            .help(Self.help(outcome))
            .accessibilityLabel(outcome.description.capitalized)
    }

    static func help(_ o: Outcome) -> String {
        switch o {
        case .accurate: "Matches AccurateRip: other people's rips of this pressing have the same audio."
        case .consistent: "Not in AccurateRip, or a pressing it doesn't have: read twice, both reads agree, no errors."
        case .suspect: "Unresolved read errors, two reads that disagree, or a mismatch with AccurateRip on a disc it has."
        }
    }
}

/// "▭ RIP TO ~/MUSIC/BIN": where the album goes (OUT1). Click to choose another folder.
struct RipToChip: View {
    let path: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Glyph(.folder, pixel: 1).foregroundStyle(BinColor.dim)
                Text("Rip to").pixelLabel(9, BinColor.dim)
                Text(path).pixelLabel(9, BinColor.bright).lineLimit(1).truncationMode(.middle)
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 6).fill(hovering ? BinColor.raised : .clear))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(BinColor.border, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .fixedSize()
        .help("Choose where Bin puts the albums it rips")
        .accessibilityLabel("Rip to \(path)")
        .accessibilityHint("Chooses another folder")
    }
}

/// "~/Music/Bin" for a path in the home folder.
func abbreviated(_ url: URL) -> String { (url.path as NSString).abbreviatingWithTildeInPath }
