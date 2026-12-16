// Quiet status (PRD B10): no alert when a rip finishes clean. A notification says what was made and how far it
// was proven; one with a problem plays the default sound. The Dock tile shows pixel progress while ripping and a
// ✓ or ✕ that stays until the window is seen.

import AppKit
import BinRip
import UserNotifications

@MainActor
final class QuietStatus {
    private let tile = DockTileView()
    private var authorized = false

    private var asked = false

    init() {
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { self.windowSeen() }
        }
    }

    /// Asked at the first rip, when there is something to notify about, not while the app is still launching
    /// (where macOS answered "Notifications are not allowed for this application" without asking, 2026-12-12).
    private func askOnce() {
        guard !asked else { return }
        asked = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error { NSLog("Bin: notifications not allowed: %@", "\(error)") }
            DispatchQueue.main.async { MainActor.assumeIsolated { self.authorized = granted } }
        }
    }

    func ripStarted() {
        askOnce()
        tile.mark = nil
        tile.fraction = 0
        install()
    }

    func progress(_ fraction: Double) {
        // Whole cells only: redraw when the lit count changes.
        let before = Int((tile.fraction ?? 0) * Double(DockTileView.cells)), after = Int(fraction * Double(DockTileView.cells))
        tile.fraction = fraction
        if before != after { NSApp.dockTile.display() }
    }

    /// nil: stopped or cancelled, nothing to say.
    func ripEnded(_ summary: DoneSummary?) {
        tile.fraction = nil
        guard let summary else { NSApp.dockTile.contentView = nil; NSApp.dockTile.display(); return }
        if !NSApp.isActive { tile.mark = summary.outcome == .suspect ? .cross : .check }
        if tile.mark == nil { NSApp.dockTile.contentView = nil } else { install() }
        NSApp.dockTile.display()
        notify(summary)
    }

    private func windowSeen() {
        guard tile.mark != nil else { return }
        tile.mark = nil
        NSApp.dockTile.contentView = nil
        NSApp.dockTile.display()
    }

    private func install() {
        if NSApp.dockTile.contentView !== tile { NSApp.dockTile.contentView = tile }
        NSApp.dockTile.display()
    }

    private func notify(_ s: DoneSummary) {
        guard authorized else { return }
        let content = UNMutableNotificationContent()
        content.title = s.title
        content.body = s.body
        if s.outcome == .suspect { content.sound = .default }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
}

/// The app's icon with a row of pixel cells across its foot while ripping, or the lasting ✓ or ✕.
final class DockTileView: NSView {
    static let cells = 12
    var fraction: Double?
    var mark: PixelGlyph?

    override func draw(_ dirtyRect: NSRect) {
        NSApp.applicationIconImage.draw(in: bounds)
        let unit = bounds.width / 128
        if let fraction {
            let lit = Int((fraction * Double(Self.cells)).rounded(.down))
            let w = 6 * unit, gap = 3 * unit, h = 16 * unit
            let total = CGFloat(Self.cells) * w + CGFloat(Self.cells - 1) * gap
            let x0 = (bounds.width - total) / 2, y = 6 * unit
            NSColor(white: 0.02, alpha: 0.9).setFill()
            NSRect(x: x0 - 4 * unit, y: y - 4 * unit, width: total + 8 * unit, height: h + 8 * unit).fill()
            for i in 0..<Self.cells {
                (i < lit ? NSColor(red: 0xFC / 255, green: 0xCD / 255, blue: 0x03 / 255, alpha: 1) : NSColor(white: 0.15, alpha: 1)).setFill()
                NSRect(x: x0 + CGFloat(i) * (w + gap), y: y, width: w, height: h).fill()
            }
        }
        if let mark {
            let rows = mark.rows
            let px = 8 * unit
            let size = NSSize(width: CGFloat(rows.map(\.count).max() ?? 0) * px, height: CGFloat(rows.count) * px)
            let origin = NSPoint(x: bounds.maxX - size.width - 8 * unit, y: 8 * unit)
            NSColor(white: 0.02, alpha: 0.95).setFill()
            NSRect(x: origin.x - 6 * unit, y: origin.y - 6 * unit, width: size.width + 12 * unit, height: size.height + 12 * unit).fill()
            (mark == .cross ? NSColor(red: 0xB3 / 255, green: 0x5C / 255, blue: 0x5C / 255, alpha: 1)
                            : NSColor(red: 0xFC / 255, green: 0xCD / 255, blue: 0x03 / 255, alpha: 1)).setFill()
            for (y, row) in rows.enumerated() {
                for (x, ch) in row.enumerated() where ch == "#" {
                    NSRect(x: origin.x + CGFloat(x) * px, y: origin.y + size.height - CGFloat(y + 1) * px, width: px, height: px).fill()
                }
            }
        }
    }
}
