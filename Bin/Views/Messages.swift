// The states with nothing to rip (PRD states 1 and DR1; design/mockups 1 and 5), and the release picker (MD2;
// mockup 2b).

import BinMetadata
import BinRip
import SwiftUI

struct CentreMessage: View {
    let glyph: PixelGlyph
    let heading: String
    let line: String

    static var noDisc: CentreMessage {
        CentreMessage(glyph: .disc, heading: "Insert a CD", line: "Bin is waiting for a disc in the \(DriveConstants.enclosure.vendor) \(DriveConstants.enclosure.product).")
    }

    static var noDrive: CentreMessage {
        CentreMessage(glyph: .disc, heading: "Connect the drive",
                      line: "Bin rips only with the \(DriveConstants.enclosure.vendor) \(DriveConstants.enclosure.product) it is calibrated for.")
    }

    var body: some View {
        VStack(spacing: 22) {
            Glyph(glyph, pixel: 8).foregroundStyle(BinColor.off)
            Text(heading).pixelLabel(22, BinColor.bright).accessibilityAddTraits(.isHeader)
            Text(line).font(.system(size: 13)).foregroundStyle(BinColor.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct WrongDriveMessage: View {
    @Environment(RipModel.self) private var model

    var body: some View {
        let enc = DriveConstants.enclosure, mech = DriveConstants.mechanism
        VStack(spacing: 20) {
            Glyph(.cross, pixel: 8).foregroundStyle(BinColor.failure)
            Text("Wrong drive").pixelLabel(22, BinColor.bright).accessibilityAddTraits(.isHeader)
            Text(explanation)
                .font(.system(size: 13)).lineSpacing(6).foregroundStyle(BinColor.soft)
                .multilineTextAlignment(.center).frame(maxWidth: 520)
            VStack(spacing: 6) {
                // The mechanism inside, as XLD reports it: the part the read offset belongs to.
                Text("Found · " + ([model.mechanism ?? model.drive].compactMap { $0 }.map { "\($0.vendor) \($0.product) · \($0.revision)" }.joined()))
                    .terminal(16, BinColor.failureText)
                Text("Expected · \(enc.vendor) \(enc.product) \(enc.revision) · \(mech.vendor) \(mech.product.split(separator: " ").last ?? "") \(mech.revision)")
                    .terminal(16, BinColor.dim)
            }
            .accessibilityElement(children: .combine)
        }
        .padding(.horizontal, 80)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension WrongDriveMessage {
    /// What is wrong, as exactly as Bin knows it. The likeliest wrong drive is another Apple SuperDrive: the
    /// same name outside, another mechanism or firmware inside, and so perhaps another read offset.
    var explanation: String {
        let enc = DriveConstants.enclosure, mech = DriveConstants.mechanism
        let why = "Bin won't rip with it, because a wrong read offset makes rips that look fine and are not."
        func short(_ d: DriveIdentity) -> String { "\(d.product.split(separator: " ").last ?? Substring(d.product)) \(d.revision)" }
        guard let drive = model.drive else {
            return "This isn't the \(enc.vendor) \(enc.product) Bin is calibrated for. \(why)"
        }
        let sameName = drive.vendor.caseInsensitiveCompare(enc.vendor) == .orderedSame
            && drive.product.caseInsensitiveCompare(enc.product) == .orderedSame
        if sameName, let m = model.mechanism, !m.matches(mech) {
            return "This \(enc.vendor) \(enc.product) has a different mechanism inside (\(short(m))) from the one Bin is calibrated for (\(short(mech))). \(why)"
        }
        if sameName {
            return "This \(enc.vendor) \(enc.product) has firmware \(drive.revision); Bin is calibrated for \(enc.revision). \(why)"
        }
        let name = "\(drive.vendor) \(drive.product)"
        let article = "AEIOUaeiou".contains(name.first ?? "x") ? "an" : "a"
        return "This is \(article) \(name), not the \(enc.vendor) \(enc.product) Bin is calibrated for. \(why)"
    }
}

struct ReleasePicker: View {
    @Environment(RipModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(model.candidates.count) releases match this disc").pixelLabel(16, BinColor.bright)
                    .accessibilityAddTraits(.isHeader)
                Text("They share the same track lengths. The barcode or catalog number on the case tells them apart.")
                    .font(.system(size: 13)).foregroundStyle(BinColor.secondary)
            }
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(Array(model.candidates.enumerated()), id: \.offset) { i, c in
                        CandidateRow(candidate: c, chosen: i == model.chosen) { model.chosen = i }
                    }
                }
            }
        }
        .padding(EdgeInsets(top: 28, leading: 24, bottom: 0, trailing: 24))
        .focusable()
        .focusEffectDisabled()
        .onMoveCommand { dir in
            if dir == .down { model.chosen = min(model.candidates.count - 1, model.chosen + 1) }
            if dir == .up { model.chosen = max(0, model.chosen - 1) }
        }
    }
}

struct CandidateRow: View {
    let candidate: ReleaseCandidate
    let chosen: Bool
    let action: () -> Void

    var body: some View {
        let c = candidate
        let kind = [c.format.isEmpty ? "CD" : c.format, c.disambiguation].filter { !$0.isEmpty }.joined(separator: ", ")
        let facts = [String(c.date.prefix(4)), c.country, c.label, c.catalogNumber, c.barcode.isEmpty ? "No barcode" : c.barcode,
                     c.mediumCount > 1 ? "\(c.mediumCount) discs" : ""].filter { !$0.isEmpty }
        Button(action: action) {
            HStack(spacing: 14) {
                Glyph(chosen ? .lampOn : .lamp, pixel: 2).foregroundStyle(chosen ? BinColor.accent : BinColor.dim)
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(Text(c.artist).foregroundStyle(BinColor.bright)) \(Text(c.title).foregroundStyle(BinColor.secondary)) \(Text(kind).foregroundStyle(BinColor.dim))")
                        .font(.system(size: 13)).lineLimit(1)
                    Text(facts.joined(separator: " · ")).terminal(16, chosen ? BinColor.soft : BinColor.dim).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
            .frame(minHeight: 64)
            .background(RoundedRectangle(cornerRadius: 6).fill(chosen ? BinColor.raised : .clear))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(chosen ? BinColor.accent : BinColor.border, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(c.artist), \(c.title), \(kind). \(facts.joined(separator: ", "))")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
