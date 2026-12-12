// Updates through Sparkle, as Cue's (Cue/Model/Updates.swift): an installed Bin checks
// https://bin.floor1point2.com/appcast.xml once a day and installs updates signed with the family's EdDSA key
// (Support/Info.plist) when the person says so. Bin › Check for Updates… checks now; Settings turns the daily check
// off. Only a Release build in /Applications runs the updater: development builds run from build/ and never offer to
// replace themselves. An update never relaunches Bin mid-rip: quitting asks first (AppDelegate).

import Foundation
import Observation
import Sparkle

@MainActor
@Observable
final class Updates {
    static let shared = Updates()

    @ObservationIgnored private let controller: SPUStandardUpdaterController?
    private(set) var canCheck = false
    @ObservationIgnored private var observation: NSKeyValueObservation?

    private init() {
        #if DEBUG
        controller = nil
        #else
        controller = Bundle.main.bundleURL.path.hasPrefix("/Applications/")
            ? SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
            : nil
        #endif
        observation = controller?.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { _, change in
            let can = change.newValue ?? false
            Task { @MainActor in Updates.shared.canCheck = can }
        }
    }

    var isAvailable: Bool { controller != nil }

    func checkNow() { controller?.checkForUpdates(nil) }

    var checksAutomatically: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? false }
        set { controller?.updater.automaticallyChecksForUpdates = newValue }
    }
}

extension Bundle {
    /// "0.0.1 (202612121530)": the version and the build, as Settings shows them.
    var versionLine: String {
        let version = object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(version) (\(build))"
    }
}
