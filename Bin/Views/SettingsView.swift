// Settings (PRD B5, OUT1): stock macOS, dark. Bin has no ripping preferences (DR2): only where albums go and
// whether the disc ejects when a rip is done (RP16), stored in BinKit's config file, which `bin` reads too; and
// Updates, as Cue's Settings › Updates.

import BinRip
import SwiftUI

struct SettingsView: View {
    @Environment(RipModel.self) private var model
    @State private var updates = Updates.shared
    @State private var automatic = Updates.shared.checksAutomatically

    var body: some View {
        Form {
            LabeledContent("Rip location") {
                HStack {
                    Text(abbreviated(model.ripLocation)).lineLimit(1).truncationMode(.middle)
                    Button("Choose…") { model.chooseRipLocation() }
                }
            }
            Text("Each album Bin rips goes in this folder. It can't be the music library: Blit moves albums there.")
                .font(.callout).foregroundStyle(.secondary)
            Toggle("Eject the disc when a rip is done", isOn: Binding(get: { model.config.effectiveEject }, set: { model.setEject($0) }))
            Section {
                LabeledContent("Bin") { Text(Bundle.main.versionLine) }
                Toggle("Check for updates every day", isOn: $automatic)
                    .onChange(of: automatic) { _, on in updates.checksAutomatically = on }
                    .disabled(!updates.isAvailable)
                HStack {
                    Spacer()
                    Button("Check Now") { updates.checkNow() }.disabled(!updates.canCheck)
                }
            } header: {
                Text("Updates")
            } footer: {
                Text(updates.isAvailable
                     ? "Updates come from bin.floor1point2.com and are signed."
                     : "Only Bin installed in Applications checks for updates. This copy is a development build.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize()
    }
}
