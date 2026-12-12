// Bin's look (PRD › Product experience, B1-B4): dark only, the family's greys, banast.as yellow for what is live
// or proven, one red for failures, Silkscreen for headings and badges, VT323 for numerals and telemetry. Copied
// from Cue's Theme.swift (CueColor, CueFont), Bin's own copy, with the values the approved mockups use
// (design/mockups, 2026-12-11).

import AppKit
import CoreText
import SwiftUI

enum BinColor {
    /// Every surface (B1).
    static let canvas = Color(white: 0.04)                  // #0A0A0A
    /// The instrument and the title strip, darker than the page (B6).
    static let bar = Color(white: 0.02)                     // #050505
    /// The cover's empty square, the chosen release, capsule buttons.
    static let raised = Color(white: 0.071)                 // #121212
    /// Row rules and the cover's edge.
    static let hairline = Color(white: 0.102)               // #1A1A1A
    /// The instrument's top edge.
    static let instrumentEdge = Color(white: 0.122)         // #1F1F1F
    /// Off cells.
    static let off = Color(white: 0.15)                     // #262626
    static let border = Color(white: 0.17)                  // #2B2B2B
    /// Outlined capsule buttons' edge.
    static let buttonEdge = Color(white: 0.23)              // #3B3B3B
    /// The window buttons as the mockups draw them.
    static let windowButton = Color(white: 0.227)           // #3A3A3A
    /// Labels, counts, tracks not read yet: 4.6:1 on the canvas.
    static let dim = Color(white: 0.49)                     // #7D7D7D
    /// Secondary text.
    static let secondary = Color(white: 0.557)              // #8E8E8E
    /// Telemetry and quiet values.
    static let soft = Color(white: 0.69)                    // #B0B0B0
    /// Text and glyphs.
    static let bright = Color(white: 0.94)                  // #F0F0F0
    /// banast.as yellow (B2): the track being read, lit cells, ACCURATE, Rip.
    static let accent = Color(red: 0xFC / 255, green: 0xCD / 255, blue: 0x03 / 255)
    /// Failures only (B3): SUSPECT, read errors, a wrong drive; its lighter tint for failure text on dark.
    static let failure = Color(red: 0xB3 / 255, green: 0x5C / 255, blue: 0x5C / 255)
    static let failureText = Color(red: 0xC9 / 255, green: 0x80 / 255, blue: 0x80 / 255)
}

enum BinFont {
    /// Registers the bundled fonts (Silkscreen, VT323; SIL OFL) once, at launch.
    static func registerBundled() {
        for url in Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? [] {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    /// Pixel headings and badges (B4).
    static func label(_ size: CGFloat = 11) -> Font {
        NSFont(name: "Silkscreen-Regular", size: size) != nil
            ? .custom("Silkscreen-Regular", fixedSize: size)
            : .system(size: size - 1, weight: .medium, design: .monospaced).smallCaps()
    }

    /// Numerals, times, CRCs, speeds and telemetry (B4).
    static func terminal(_ size: CGFloat) -> Font {
        NSFont(name: "VT323-Regular", size: size) != nil
            ? .custom("VT323-Regular", fixedSize: size)
            : .system(size: size * 0.72, design: .monospaced)
    }
}

extension View {
    /// A pixel label: Silkscreen, upper case, tracked 3% as the mockups set it.
    func pixelLabel(_ size: CGFloat = 11, _ color: Color = BinColor.dim) -> some View {
        font(BinFont.label(size)).tracking(size * 0.03).textCase(.uppercase).foregroundStyle(color)
    }

    /// Interface labels: SF Pro capitals tracked 8% (B4): buttons.
    func chromeLabel(_ size: CGFloat = 12, weight: Font.Weight = .semibold) -> some View {
        font(.system(size: size, weight: weight)).tracking(size * 0.08).textCase(.uppercase)
    }

    /// Terminal text: VT323, upper case.
    func terminal(_ size: CGFloat, _ color: Color = BinColor.soft) -> some View {
        font(BinFont.terminal(size)).tracking(size * 0.03).textCase(.uppercase).foregroundStyle(color)
    }
}

/// Times as the instrument shows them: zero-padded, fixed width (B9).
func clock(_ seconds: Double) -> String {
    let s = Int(max(0, seconds).rounded(.down))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%02d:%02d", s / 60, s % 60)
}

/// A track's length from samples, as the track list shows it.
func clock(samples: Int64) -> String { clock(Double(samples) / 44_100) }

/// Two digits, or three on a disc of a hundred tracks or more (OUT3).
func trackNumber(_ n: Int, of count: Int = 0) -> String { String(format: count >= 100 ? "%03d" : "%02d", n) }
