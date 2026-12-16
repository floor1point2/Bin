// The window (PRD B5, design/mockups): 920 by 660, dark only, no sidebar and no toolbar. The 40-point title strip
// (the app's name centred, the drive's name and state at the right), the state's own content, and the instrument
// along the bottom in every state (B9).

import AppKit
import BinRip
import SwiftUI

struct ContentView: View {
    @Environment(RipModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            TitleStrip()
            Group {
                switch model.screen {
                case .noDrive: CentreMessage.noDrive
                case .noDisc: CentreMessage.noDisc
                case .wrongDrive: WrongDriveMessage()
                case .choosing: ReleasePicker()
                case .reading, .ready, .ripping, .done: DiscView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            Instrument()
        }
        .ignoresSafeArea()   // the strip sits where the title bar was
        // 660 in all: the hidden title bar's 32 points are added above this frame, and the strip fills them.
        .frame(width: 920, height: 660 - 32)
        .background(BinColor.canvas)
        .foregroundStyle(BinColor.bright)
        .tint(BinColor.accent)
        .preferredColorScheme(.dark)
        .background(WindowConfigurator())
        .alert("Bin", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            Button("OK") { model.problem = nil }
        } message: {
            Text(model.problem ?? "")
        }
        .alert("“\(model.askExisting ?? "")” is already in \(abbreviated(model.ripLocation))",
               isPresented: Binding(get: { model.askExisting != nil }, set: { if !$0 { model.askExisting = nil } })) {
            Button("Keep Both") { model.askExisting = nil; model.rip(choice: .keepBoth) }
            Button("Replace") { model.askExisting = nil; model.rip(choice: .replace) }
            Button("Cancel", role: .cancel) { model.askExisting = nil }
        } message: {
            Text("Keep Both rips beside it with a number on the name. Replace moves the old folder to the Trash once the new rip is in place.")
        }
    }
}

/// Where the title bar was: near-black, the app's name in the middle, the drive at the right (DR1), a hairline
/// under it. AppKit's title bar, transparent, sits above it: the window drags and the buttons work as usual.
struct TitleStrip: View {
    @Environment(RipModel.self) private var model

    var body: some View {
        // As the mockups lay it out: room for the window buttons, the name centred in what's left, the drive.
        // The name in the middle of the window, whatever the drive's text at the right is: centred in what was
        // left beside it, it moved as that text changed ("2.03", "Ejected").
        HStack(spacing: 12) {
            Spacer(minLength: 0)
            HStack(spacing: 6) { driveState }
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
        .frame(maxWidth: .infinity)
        .overlay {
            Text("Bin").pixelLabel(11, BinColor.soft)
                .accessibilityAddTraits(.isHeader)
        }
        .background(BinColor.bar)
        .overlay(alignment: .bottom) { Rectangle().fill(BinColor.hairline).frame(height: 1) }
    }

    @ViewBuilder private var driveState: some View {
        if let drive = model.drive {
            if model.screen == .wrongDrive || !model.driveIsCalibrated {
                let shown = drive   // the enclosure, as the person knows the drive (mockup 5)
                Glyph(.cross, pixel: 2).foregroundStyle(BinColor.failure).scaleEffect(1)
                // Another SuperDrive looks the same from outside: what differs is the mechanism inside it.
                let inside = drive.matches(DriveConstants.enclosure) ? model.mechanism : nil
                let name = inside.map { "\(shown.vendor) \(shown.product) · \($0.product.split(separator: " ").last ?? "") \($0.revision)" }
                    ?? "\(shown.vendor) \(shown.product) · \(shown.revision)"
                Text(name).terminal(15, BinColor.failureText)
                    .accessibilityLabel("Wrong drive: \(name)")
            } else {
                Glyph(.lampOn, pixel: 2).foregroundStyle(BinColor.accent)
                Text("\(drive.vendor) \(drive.product) · \(model.ejected ? "Ejected" : drive.revision)").terminal(15, BinColor.soft)
                    .accessibilityLabel("Drive: \(drive.vendor) \(drive.product)" + (model.ejected ? ", disc ejected" : ", revision \(drive.revision)"))
            }
        } else {
            Glyph(.lamp, pixel: 2).foregroundStyle(BinColor.dim)
            Text("No drive").terminal(15, BinColor.dim)
        }
    }
}

/// The window as Bin wants it: title hidden, title bar transparent over the strip, not resizable, dark.
struct WindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> Configurator { Configurator() }
    func updateNSView(_ nsView: Configurator, context: Context) {}

    final class Configurator: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.styleMask.insert(.fullSizeContentView)
            window.styleMask.remove(.resizable)
            window.isMovableByWindowBackground = false
            window.backgroundColor = NSColor(white: 0.02, alpha: 1)
            window.standardWindowButton(.zoomButton)?.isEnabled = false
            centreButtons()
            // No field is chosen until the person clicks one: the album opens to be read, not edited.
            DispatchQueue.main.async { window.makeFirstResponder(nil) }
        }

        override func layout() {
            super.layout()
            centreButtons()
        }

        /// The window buttons in the middle of the 40-point strip, as the mockups place them (their centre 20
        /// points down; AppKit's title bar puts it about 14 down).
        private func centreButtons() {
            guard let window, let close = window.standardWindowButton(.closeButton), let bar = close.superview else { return }
            DispatchQueue.main.async {
                for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                    guard let b = window.standardWindowButton(kind) else { continue }
                    let fromTop = 20 - b.frame.height / 2
                    let y = bar.isFlipped ? fromTop : bar.bounds.height - fromTop - b.frame.height
                    if abs(b.frame.origin.y - y) > 0.5 { b.setFrameOrigin(NSPoint(x: b.frame.origin.x + (kind == .closeButton ? 0 : 0), y: y)) }
                }
            }
        }
    }
}
