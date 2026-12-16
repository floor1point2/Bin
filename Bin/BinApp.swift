// Bin: a native macOS CD ripper that does one thing, secure and verified FLAC from one drive (PRD.md). The app is
// delivery stage 6: one window over the BinKit engine, dark only (B1, B5), with Settings, menus and alerts stock.

import AppKit
import BinRip
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)   // dark only, menus and alerts too (B1)
        BinFont.registerBundled()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Quitting mid-rip cancels it first, so nothing is left under the album's name (OUT10).
    @MainActor func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard BinApp.model.screen == .ripping else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Stop the rip and quit?"
        alert.informativeText = "Nothing is put under the album's name; what was read so far stays in a hidden folder in the rip location."
        alert.addButton(withTitle: "Stop and Quit")
        alert.addButton(withTitle: "Keep Ripping")
        guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        // The rip stops at the end of its current read, removes the track it was writing and gives the disc
        // back; the app goes when it has (RipModel.quitIfAsked). Quitting at once skipped all of that.
        BinApp.model.cancelAndQuit()
        return .terminateLater
    }
}

@main
struct BinApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @MainActor static let model = RipModel()
    private var model: RipModel { BinApp.model }

    init() {
        #if DEBUG
        if DebugStates.apply(to: BinApp.model) { return }
        // -BinRipLocation path: rip there for this run only, without saving it (tests rip under rips/).
        if let path = UserDefaults.standard.string(forKey: "BinRipLocation") { BinApp.model.config.ripLocation = path }
        #endif
        BinApp.model.start()
        _ = Updates.shared   // starts the daily check in an installed copy
    }

    var body: some Scene {
        Window("Bin", id: "main") {
            ContentView()
                .environment(model)
                #if DEBUG
                .onAppear { DebugStates.snapshotIfAsked() }
                #endif
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultSize(width: 920, height: 660)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { Updates.shared.checkNow() }
                    .disabled(!Updates.shared.canCheck)
            }
            CommandMenu("Disc") {
                // Return is the Rip button's own (the window's default button), not the menu's: a menu key
                // equivalent would take Return from the fields being edited.
                Button("Rip") { model.rip() }
                    .disabled(!model.canRip)
                Button("Cancel Rip") { model.cancel() }
                    .keyboardShortcut(".", modifiers: .command)
                    .disabled(model.screen != .ripping)
                Button("Choose Another Release…") { model.chooseAgain() }
                    .disabled(!model.canChooseAgain)
                Button("Enter by Hand") { model.enterByHand() }
                    .disabled(!(model.canSkipLookup || model.screen == .choosing))
                Divider()
                if model.suspectTracks.count > 1 {
                    Button("Re-rip Suspect Tracks") { model.reripSuspects() }
                        .disabled(model.screen != .done)
                }
                ForEach(model.suspectTracks, id: \.self) { n in
                    Button("Re-rip Track \(trackNumber(n))") { model.rerip(n) }
                        .disabled(model.screen != .done)
                }
                if !model.suspectTracks.isEmpty { Divider() }
                Button("Show in Finder") { model.showInFinder() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                    .disabled(model.report?.albumFolder == nil)
                Button("Eject") { model.eject() }
                    .keyboardShortcut("e", modifiers: .command)
                    .disabled(!model.canEject)
                Divider()
                Button("Choose Rip Location…") { model.chooseRipLocation() }
                    .disabled(model.screen == .ripping)
            }
        }

        Settings {
            SettingsView().environment(model)
        }
    }
}
