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
