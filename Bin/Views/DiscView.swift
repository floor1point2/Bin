// The disc (PRD states 2-4; design/mockups 2, 3, 4, 4b, 4c): the cover and the album's fields on the left with
// the folder the rip will make, the track list on the right. Fields edit in place before the rip (MD4); the
// folder name follows them (OUT4). Each track's row carries its own cells (B7, 2026-12-11) and its outcome as a
// glyph and a word (B6, V4).

import AppKit
import BinMetadata
import BinRip
import SwiftUI
import UniformTypeIdentifiers

struct DiscView: View {
    var body: some View {
        HStack(alignment: .top, spacing: 28) {
            AlbumPanel().frame(width: 232)
            TrackList()
        }
        .padding(EdgeInsets(top: 20, leading: 24, bottom: 0, trailing: 24))
    }
}

// MARK: - The cover and the fields

struct AlbumPanel: View {
    @Environment(RipModel.self) private var model
    @State private var dropping = false

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 18) {
            cover
            VStack(alignment: .leading, spacing: 9) {
                Field(label: "Artist", text: $model.albumArtist)
                Field(label: "Album", text: $model.album.album)
                Field(label: "Edition", text: $model.album.edition, placeholder: "None")
                Field(label: "Year", text: $model.year)
                Field(label: "Genre", text: $model.album.genre)
            }
            .disabled(!model.editable)
            VStack(alignment: .leading, spacing: 4) {
                Text("Folder").pixelLabel(9)
                folder
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var cover: some View {
        ZStack {
            Rectangle().fill(BinColor.raised)
            if let image = model.coverImage {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            } else {
                Text(model.lookingUp ? "Cover.jpg" : model.screen == .reading ? "Cover.jpg" : model.album.releaseID == nil ? "Drop a cover" : "No cover")
                    .pixelLabel(10, BinColor.dim)
            }
        }
        .frame(width: 232, height: 232)
        .overlay(Rectangle().strokeBorder(dropping ? BinColor.accent : BinColor.hairline, lineWidth: 1))
        .onDrop(of: [.fileURL, .image], isTargeted: $dropping) { providers in
            guard let p = providers.first else { return false }
            if p.canLoadObject(ofClass: URL.self) {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, let data = try? Data(contentsOf: url) else { return }
                    DispatchQueue.main.async { MainActor.assumeIsolated { model.dropCover(data) } }
                }
                return true
            }
            p.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                guard let data else { return }
                DispatchQueue.main.async { MainActor.assumeIsolated { model.dropCover(data) } }
            }
            return true
        }
        .help("Drop an image here to use it as the cover (Cover.jpg)")
        .accessibilityElement()
        .accessibilityLabel(model.coverImage == nil ? "No cover. Drop an image to add one." : "Cover. Drop an image to replace it.")
    }

    @ViewBuilder private var folder: some View {
        let suspect = model.report?.album == .suspect
        let name = model.folderName
        if suspect, name.hasSuffix(" [SUSPECT]") {
            Text("\(Text(String(name.dropLast(" [SUSPECT]".count))).foregroundStyle(BinColor.soft)) \(Text("[SUSPECT]").foregroundStyle(BinColor.failureText))")
                .font(.system(size: 12)).lineSpacing(2)
        } else {
            Text(name.isEmpty ? "—" : name).font(.system(size: 12)).foregroundStyle(BinColor.soft).lineSpacing(2)
        }
    }
}

/// A label in pixel capitals and the value in SF Pro, editable in place, over a hairline. A long value wraps to a
/// second line rather than being cut off mid-word ("Downsizing the American D", 2026-12-15); a line break typed or
/// pasted into it is taken out, since every field is one line in the tags and the folder name.
struct Field: View {
    let label: String
    @Binding var text: String
    var placeholder = ""
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label).pixelLabel(9).frame(width: 56, alignment: .leading)
            VStack(spacing: 3) {
                TextField(label, text: Binding(get: { text }, set: { text = $0.replacingOccurrences(of: "\n", with: " ") }),
                          prompt: Text(placeholder).foregroundStyle(BinColor.dim), axis: .vertical)
                    .lineLimit(1...2)
                    .fixedSize(horizontal: false, vertical: true)   // the height of its lines, not one line's
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(BinColor.bright)
                    .accessibilityLabel(label)
                Rectangle().fill(BinColor.hairline).frame(height: 1)
            }
        }
    }
}

// MARK: - The track list

struct TrackList: View {
    @Environment(RipModel.self) private var model

    private var showsCells: Bool { model.screen == .ripping || model.screen == .done }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.tracks) { t in TrackRow(track: t, showsCells: showsCells) }
                }
            }
            .scrollIndicators(.automatic)
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            Text("Tracks").pixelLabel(10).accessibilityAddTraits(.isHeader)
            Spacer()
            if showsCells {
                HStack(spacing: 12) {
                    legend(BinColor.accent, "Read")
                    legend(BinColor.dim, "Re-read")
                    legend(BinColor.failure, "Failed")
                    Text("\(trackNumber(finished)) / \(trackNumber(model.tracks.count))").terminal(16, BinColor.dim)
                        .padding(.leading, 6)
                        .accessibilityLabel("\(finished) of \(model.tracks.count) tracks read")
                }
            } else if !model.tracks.isEmpty {
                Text("\(trackNumber(model.tracks.count)) · \(clock(samples: model.totalSamples))").terminal(16, BinColor.dim)
                    .accessibilityLabel("\(model.tracks.count) tracks, \(clock(samples: model.totalSamples))")
            }
        }
        .frame(height: 22)
        .padding(.bottom, 1)
        .overlay(alignment: .bottom) { Rectangle().fill(BinColor.border).frame(height: 1) }
    }

    private var finished: Int {
        model.rows.values.filter { if case .waiting = $0 { false } else if case .reading = $0 { false } else { true } }.count
    }

    private func legend(_ color: Color, _ word: String) -> some View {
        HStack(spacing: 5) {
            Rectangle().fill(color).frame(width: 4, height: 10)
            Text(word).pixelLabel(9)
        }
        .accessibilityHidden(true)
    }
}

struct TrackRow: View {
    @Environment(RipModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let track: DiscTrack
    let showsCells: Bool

    private var state: RowState { model.rows[track.number] ?? .waiting }
    private var isReading: Bool { if case .reading = state { true } else { false } }
    private var isSuspect: Bool { if case .outcome(let v, _) = state, v.outcome == .suspect { true } else { false } }

    private var titleColor: Color {
        if isSuspect { return BinColor.failureText }
        if isReading { return BinColor.accent }
        if model.screen == .ripping, case .waiting = state { return BinColor.dim }
        return BinColor.bright
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(trackNumber(track.number, of: model.tracks.count))
                .terminal(16, isReading ? BinColor.accent : isSuspect ? BinColor.failureText : BinColor.dim)
                .frame(width: 22, alignment: .trailing)
            title.frame(maxWidth: .infinity, alignment: .leading)
            if showsCells {
                PixelCells(states: cells, label: "Track \(track.number) read", spokenValue: spokenProgress)
                    .frame(width: 154)
                // One width for every row, so the cells line up down the list whatever the status says.
                status.lineLimit(1).minimumScaleFactor(0.8).frame(width: 132, alignment: .trailing)
            }
            Text(clock(samples: track.length)).terminal(16, BinColor.dim).frame(width: 44, alignment: .trailing)
                .accessibilityLabel("length \(clock(samples: track.length))")
        }
        .frame(height: 30)
        .padding(.bottom, 1)
        .overlay(alignment: .bottom) { Rectangle().fill(BinColor.hairline).frame(height: 1) }
        .accessibilityElement(children: .combine)
        .contextMenu {
            if model.screen == .done, isSuspect {
                Button("Re-rip Track \(trackNumber(track.number))") { model.rerip(track.number) }
            }
        }
    }

    @ViewBuilder private var title: some View {
        @Bindable var model = model
        let differ = model.trackArtistsDiffer || model.showTrackArtists
        if model.editable {
            HStack(spacing: 6) {
                if differ {
                    TextField("Artist", text: Binding(get: { model.trackArtist(track.number) }, set: { model.setTrackArtist(track.number, $0) }),
                              prompt: Text("Artist").foregroundStyle(BinColor.dim))
                        .textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(BinColor.secondary)
                        .fixedSize()
                        .accessibilityLabel("Track \(track.number) artist")
                    Text("-").foregroundStyle(BinColor.dim).font(.system(size: 13))
                }
                TextField("Title", text: Binding(get: { model.title(track.number) }, set: { model.setTitle(track.number, $0) }),
                          prompt: Text("Track \(trackNumber(track.number))").foregroundStyle(BinColor.dim))
                    .textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(titleColor)
                    .accessibilityLabel("Track \(track.number) title")
            }
            .contextMenu {
                Toggle("Edit Track Artists", isOn: $model.showTrackArtists)
            }
        } else {
            let t = model.title(track.number)
            let shown = t.isEmpty ? "Track \(trackNumber(track.number))" : t
            (differ ? Text("\(Text(model.trackArtist(track.number) + " - ").foregroundStyle(BinColor.secondary))\(shown)") : Text(shown))
                .font(.system(size: 13)).foregroundStyle(titleColor).lineLimit(1).truncationMode(.tail)
        }
    }

    private func cells(_ count: Int) -> [CellState] {
        guard let t = model.map.tracks[track.number] else { return Array(repeating: .unread, count: count) }
        // Reduce Motion stills the row being read: it shows its cells when the track is done (B8).
        if reduceMotion, isReading, model.currentPass == .copy {
            return t.cells(count).map { $0 == .read ? .unread : $0 }
        }
        return t.cells(count)
    }

    private var spokenProgress: String {
        guard let t = model.map.tracks[track.number] else { return "" }
        var s = "\(Int(t.fraction * 100)) percent"
        if t.reReadCount > 0 { s += ", \(t.reReadCount) re-reads" }
        if t.failureCount > 0 { s += ", \(t.failureCount) failed sectors" }
        return s
    }

    @ViewBuilder private var status: some View {
        switch state {
        case .waiting:
            Color.clear.frame(height: 1)
        case .reading(let pass):
            Text((pass == .copy ? "Reading" : "Second read") + (model.speed > 0 ? String(format: " · %.1f×", model.speed) : ""))
                .terminal(16, BinColor.accent)
        case .read(let f):
            if f.vouchedForByAccurateRip {
                outcomeLabel(.check, BinColor.accent, "Accurate (\(f.accurateRipConfidence))", BinColor.soft)
            } else {
                // Waiting for its second read (RP3), after the other tracks; the reason goes to VoiceOver and the tooltip.
                let why = f.accurateRipMismatch ? "doesn't match AccurateRip" : f.accurateRipStatus == 1 ? "not in AccurateRip" : "not proven yet"
                Text("Read again").terminal(16, BinColor.dim)
                    .help("To be read a second time: \(why)")
                    .accessibilityLabel("To be read a second time, \(why)")
            }
        case .outcome(let v, let f):
            switch v.outcome {
            case .accurate: outcomeLabel(.check, BinColor.accent, "Accurate (\(f.accurateRipConfidence))", BinColor.soft)
            case .consistent: outcomeLabel(.lamp, BinColor.soft, "Consistent", BinColor.soft)
            case .suspect: outcomeLabel(.cross, BinColor.failure, "Suspect", BinColor.failureText)
                .help(v.reasons.joined(separator: "; "))
            }
        }
    }

    private func outcomeLabel(_ glyph: PixelGlyph, _ glyphColor: Color, _ word: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Glyph(glyph, pixel: 2).foregroundStyle(glyphColor)
            Text(word).terminal(16, color)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(word)
    }
}
