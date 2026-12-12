// The pixel pieces (PRD B6-B8): glyphs drawn from ASCII art on a strict grid, as Cue's PixelGlyph is (Bin's own
// set, from the approved mockups' 7×7 sheet), and progress as discrete 4×10 cells, never a smooth bar.

import AppKit
import BinRip
import SwiftUI

enum PixelGlyph: String, CaseIterable {
    case check, cross, lamp, lampOn, eject, folder, play, disc

    /// `#` on. Rows may differ in length; the glyph is as wide as the longest. From
    /// design/mockups/0-palette-type-glyphs.html.
    var rows: [String] {
        switch self {
        case .check: ["......#", ".....#.", "#...#..", ".#.#...", "..#...."]
        case .cross: ["#.....#", ".#...#.", "..#.#..", "...#...", "..#.#..", ".#...#.", "#.....#"]
        case .lamp: [".......", "..###..", "..#.#..", "..###..", "......."]   // unlit: waiting, CONSISTENT
        case .lampOn: [".......", "..###..", "..###..", "..###..", "......."]
        case .eject: ["...#...", "..###..", ".#####.", "#######", ".......", "#######", "#######"]
        case .folder: ["###....", "#######", "#.....#", "#.....#", "#.....#", "#######"]
        case .play: ["#...", "##..", "###.", "####", "###.", "##..", "#..."]
        case .disc: ["....#####....", "..##.....##..", ".#.........#.", ".#.........#.", "#.....#.....#",
                     "#....#.#....#", "#...#...#...#", "#....#.#....#", "#.....#.....#", ".#.........#.",
                     ".#.........#.", "..##.....##..", "....#####...."]
        }
    }

    /// What VoiceOver says for it: every glyph is spoken as its word (PRD › Keyboard and accessibility).
    var spoken: String {
        switch self {
        case .check: "Accurate"
        case .cross: "Suspect"
        case .lamp: "Consistent"
        case .lampOn: "On"
        case .eject: "Eject"
        case .folder: "Folder"
        case .play: "Rip"
        case .disc: "Disc"
        }
    }

    /// A template image with `pixel` points per cell (whole points, so edges stay crisp).
    @MainActor
    func image(pixel: CGFloat) -> NSImage {
        let key = "\(rawValue)@\(pixel)"
        if let cached = Self.cache[key] { return cached }
        let width = CGFloat(rows.map(\.count).max() ?? 0), height = CGFloat(rows.count)
        let rows = self.rows
        let image = NSImage(size: NSSize(width: width * pixel, height: height * pixel), flipped: true) { _ in
            NSColor.black.setFill()
            for (y, row) in rows.enumerated() {
                for (x, ch) in row.enumerated() where ch == "#" {
                    NSRect(x: CGFloat(x) * pixel, y: CGFloat(y) * pixel, width: pixel, height: pixel).fill()
                }
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = spoken
        Self.cache[key] = image
        return image
    }

    @MainActor private static var cache: [String: NSImage] = [:]
}

/// A pixel glyph in the current foreground style. Hidden from VoiceOver unless `spoken`: where it carries meaning
/// on its own (an outcome), the row or badge beside it says the word.
struct Glyph: View {
    let glyph: PixelGlyph
    var pixel: CGFloat = 2

    init(_ glyph: PixelGlyph, pixel: CGFloat = 2) {
        self.glyph = glyph
        self.pixel = pixel
    }

    var body: some View {
        Image(nsImage: glyph.image(pixel: pixel)).renderingMode(.template).accessibilityHidden(true)
    }
}

/// Progress as discrete cells (B6): 4×10 points with 2-point gaps, as many as fit. Lit in the accent when read,
/// the dim grey where sectors needed re-reads, the failure red where the drive gave up (B7, 2026-12-11).
struct PixelCells: View {
    /// The states for `count` cells.
    let states: (Int) -> [CellState]
    var label = "Progress"
    var spokenValue = ""

    var body: some View {
        Canvas { g, size in
            let count = max(1, Int((size.width + 2) / 6))
            for (i, s) in states(count).enumerated() {
                let color: Color = switch s {
                case .unread: BinColor.off
                case .read: BinColor.accent
                case .reRead: BinColor.dim
                case .failed: BinColor.failure
                }
                g.fill(Path(CGRect(x: CGFloat(i) * 6, y: 0, width: 4, height: size.height)), with: .color(color))
            }
        }
        .frame(height: 10)
        .accessibilityElement()
        // The value goes in the label: SwiftUI drops a separate value from these cells, and from a row combined
        // around them (checked through the accessibility API, 2026-12-11).
        .accessibilityLabel(spokenValue.isEmpty ? label : "\(label): \(spokenValue)")
        .accessibilityAddTraits(.updatesFrequently)
    }
}
