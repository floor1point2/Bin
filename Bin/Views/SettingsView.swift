// Settings (PRD B5, OUT1): stock macOS, dark. Bin has no ripping preferences (DR2): only where albums go and
// whether the disc ejects when a rip is done (RP16). Stored in BinKit's config file, which `bin` reads too.

import BinRip
import SwiftUI

struct SettingsView: View {
    @Environment(RipModel.self) private var model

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
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize()
    }
}
