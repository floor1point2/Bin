// The window's states over BinKit's engine (PRD › The states of the window): no drive or no disc, the disc read
// (MusicBrainz, the release picker, fields to edit), ripping, done, and the wrong drive (DR1). Drive and network
// work goes to the drive thread (T5); what it finds comes back here, on the main actor.

import AppKit
import BinMetadata
import BinNaming
import BinRip
import Observation
import SwiftUI
import XLDCore

/// One audio track of the disc: its number and the samples the rip reads (gap appended, RP8).
struct DiscTrack: Identifiable, Equatable {
    var number: Int
    var length: Int64
    var id: Int { number }
}

/// What a track's row says in its status column.
enum RowState: Equatable {
    case waiting
    case reading(ReadPass)
    /// Read once; XLD's AccurateRip answer so far. Final only in the report (RP4).
    case read(TrackFacts)
    case outcome(Verdict, TrackFacts)
}

@Observable @MainActor
final class RipModel {
    enum Screen: Equatable { case noDrive, noDisc, wrongDrive, reading, choosing, ready, ripping, done }

    var screen: Screen = .noDisc

    // The drive (DR1).
    /// The drive as macOS names it: the enclosure.
    var drive: DriveIdentity?
    /// The mechanism, once a disc has been opened through XLD.
    var mechanism: DriveIdentity?
    var ejected = false
    var device: String?

    // The disc and its fields (MD1-MD8).
    var tracks: [DiscTrack] = []
    var album = AlbumMetadata()
    var candidates: [ReleaseCandidate] = []
    var chosen = 0
    var cover: CoverArt.Result?
    var coverImage: NSImage?
    /// The disc's own CD-Text, or blank fields with its tracks, for Enter by Hand (MD3).
    var handEntry = AlbumMetadata()
    /// The instrument's line in the disc-read states.
    var discLine = ""
    var lookingUp = false
    var accurateRipID = ""
    /// The disc is open through XLD on the drive thread (mirrored here; the handle is the drive thread's).
    var discOpen = false

    // The rip (B6, B7).
    var map = DiscReadMap(lengths: [:])
    var rows: [Int: RowState] = [:]
    var currentTrack: Int?
    var currentPass: ReadPass = .copy
    var currentDone: Int64 = 0
    var speed: Double = 0
    var started: Date?
    var finishing = false
    var stage = ""
    /// Seconds since the rip started, ticking while it runs; frozen when it ends.
    var elapsed: TimeInterval = 0
    var report: RipReport?
    var reripping: Int?
    var pendingRerip: Int?
    /// Re-reads over the whole rip, for the done line.
    var reReads: Int { map.reReadCount }

    var config = Config.load()
    var problem: String?
    var askExisting: String?

    @ObservationIgnored private let worker = DriveWorker()
    @ObservationIgnored private let handle = DiscHandle()
    @ObservationIgnored private let monitor = DriveMonitor()
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var speedSamples: [(Date, Int64)] = []
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored let status = QuietStatus()
    @ObservationIgnored var debugFixture = false

    var ripLocation: URL { URL(fileURLWithPath: (config.effectiveRipLocation as NSString).expandingTildeInPath) }

    func start() {
        monitor.onDrives = { [weak self] in self?.drivesChanged($0) }
        monitor.onDiscAppeared = { [weak self] in self?.discAppeared($0) }
        monitor.onDiscDisappeared = { [weak self] in self?.discDisappeared($0) }
        monitor.start()
    }

    // MARK: - The drive and the disc coming and going

    var driveIsCalibrated: Bool {
        guard let drive, drive.matches(DriveConstants.enclosure) else { return false }
        return mechanism.map { $0.matches(DriveConstants.mechanism) } ?? true
    }

    private func drivesChanged(_ drives: [DriveIdentity]) {
        drive = drives.first { $0.matches(DriveConstants.enclosure) } ?? drives.first
        guard screen != .ripping else { return }
        if drive == nil {
            mechanism = nil
            if screen != .done { screen = .noDrive }
        } else if !driveIsCalibrated {
            screen = .wrongDrive
        } else if screen == .noDrive || screen == .wrongDrive {
            screen = device == nil ? .noDisc : screen
            if let device { discAppeared(device) }
        }
    }

    private func discAppeared(_ device: String) {
        self.device = device
        ejected = false
        guard screen != .ripping, drive == nil || driveIsCalibrated else { return }
        if let n = pendingRerip, report != nil {
            pendingRerip = nil
            rerip(n)
            return
        }
        read(device)
    }

    private func discDisappeared(_ device: String) {
        guard device == self.device else { return }
        self.device = nil
        discOpen = false
        generation += 1
        let handle = self.handle
        worker.async { handle.close(eject: false) }
        switch screen {
        case .ripping: break   // the rip fails on its own and says so
        case .done: ejected = true
        case .wrongDrive, .noDrive: break
        default: clearDisc(); screen = drive == nil ? .noDrive : .noDisc
        }
    }

    private func clearDisc() {
        tracks = []; album = AlbumMetadata(); handEntry = AlbumMetadata(); candidates = []; chosen = 0
        cover = nil; coverImage = nil; discLine = ""; lookingUp = false; accurateRipID = ""
        map = DiscReadMap(lengths: [:]); rows = [:]; report = nil; currentTrack = nil; started = nil; elapsed = 0
        pendingRerip = nil
    }

    // MARK: - Reading the disc and looking it up (MD1-MD3)

    private func read(_ device: String) {
        clearDisc()
        screen = .reading
        discLine = "Reading the disc"
        generation += 1
        let gen = generation
        let handle = self.handle
        worker.async {
            handle.close(eject: false)
            let disc: OpenDisc
            do { disc = try OpenDisc(device: device, enforceLock: false) }
            catch { onMain { self.readFailed("\(error)", gen) }; return }
            let mechanism = disc.mechanism
            if DriveLock.refusal(enclosure: disc.enclosure, mechanism: mechanism) != nil {
                disc.close(eject: false)
                onMain { self.mechanism = mechanism; self.screen = .wrongDrive }
                return
            }
            handle.disc = disc
            let lengths = disc.ripLengths
            let tracks = disc.audioTracks.map { DiscTrack(number: Int($0.number), length: lengths[Int($0.number)] ?? $0.frames) }
            var hand = disc.cdText
            if hand.tracks.isEmpty { hand.tracks = tracks.map { TrackMetadata(number: $0.number, title: "", artist: "") } }
            let arID = disc.accurateRipID.string
            let discID = disc.musicBrainzDiscID, toc = disc.toc
            onMain { self.discRead(tracks, hand: hand, mechanism: mechanism, accurateRipID: arID, gen) }

            let mb = MusicBrainzClient()
            let found: [ReleaseCandidate]
            do { found = try mb.releases(discID: discID, toc: toc) }
            catch { onMain { self.noRelease(offline: true, gen) }; return }
            onMain { self.releasesFound(found, gen) }
            if found.count == 1 { RipModel.fetch(found[0].id, discID: discID, trackCount: tracks.count, gen: gen, model: self) }
        }
    }

    nonisolated private static func fetch(_ releaseID: String, discID: String, trackCount: Int, gen: Int, model: RipModel) {
        do {
            var album = try MusicBrainzClient().album(releaseID: releaseID, discID: discID, trackCount: trackCount)
            album.discID = discID
            let cover = try? CoverArt.front(releaseID: releaseID)
            let done = album
            onMain { [weak model] in model?.albumLoaded(done, cover: cover ?? nil, gen) }
        } catch {
            onMain { [weak model] in model?.noRelease(offline: true, gen) }
        }
    }

    private func readFailed(_ message: String, _ gen: Int) {
        guard gen == generation else { return }
        problem = message
        screen = .noDisc
        discLine = ""
    }

    private func discRead(_ tracks: [DiscTrack], hand: AlbumMetadata, mechanism: DriveIdentity, accurateRipID: String, _ gen: Int) {
        guard gen == generation else { return }
        self.tracks = tracks
        self.mechanism = mechanism
        self.accurateRipID = accurateRipID
        handEntry = hand
        album = hand
        discOpen = true
        map = DiscReadMap(lengths: Dictionary(uniqueKeysWithValues: tracks.map { ($0.number, $0.length) }))
        rows = Dictionary(uniqueKeysWithValues: tracks.map { ($0.number, RowState.waiting) })
        lookingUp = true
        discLine = "\(trackNumber(tracks.count)) tracks · \(clock(samples: totalSamples)) · looking up MusicBrainz"
    }

    var totalSamples: Int64 { tracks.reduce(0) { $0 + $1.length } }

    private func releasesFound(_ found: [ReleaseCandidate], _ gen: Int) {
        guard gen == generation else { return }
        candidates = found
        chosen = 0
        switch found.count {
        case 0: noRelease(offline: false, gen)
        case 1: break   // fetching it
        default:
            lookingUp = false
            screen = .choosing
            discLine = "\(trackNumber(tracks.count)) tracks · \(clock(samples: totalSamples)) · MusicBrainz \(found.count) releases"
        }
    }

    private func noRelease(offline: Bool, _ gen: Int) {
        guard gen == generation else { return }
        lookingUp = false
        album = handEntry
        let source = handEntry.source == .cdText ? "CD-Text" : "Enter the fields"
        discLine = (offline ? "Ready · MusicBrainz didn't answer · " : "Ready · not in MusicBrainz · ") + source
        screen = .ready
    }

    private func albumLoaded(_ loaded: AlbumMetadata, cover: CoverArt.Result?, _ gen: Int) {
        guard gen == generation else { return }
        lookingUp = false
        var a = loaded
        for t in tracks where a.track(t.number) == nil { a.tracks.append(TrackMetadata(number: t.number, title: "", artist: a.albumArtist)) }
        for i in a.tracks.indices where a.tracks[i].artist.isEmpty { a.tracks[i].artist = a.albumArtist }
        album = a
        self.cover = cover
        coverImage = cover.flatMap { NSImage(data: $0.jpeg) }
        let c = candidates.indices.contains(chosen) ? candidates[chosen] : nil
        var parts = ["Ready", "MusicBrainz \(candidates.count) release\(candidates.count == 1 ? "" : "s")"]
        if let c {
            let where_ = [c.country, String(c.date.prefix(4))].filter { !$0.isEmpty }.joined(separator: " ")
            if !where_.isEmpty { parts.append(where_) }
            let label = [c.label, c.catalogNumber].filter { !$0.isEmpty }.joined(separator: " ")
            if !label.isEmpty { parts.append(label) }
        }
        if cover == nil { parts.append("no cover") }
        discLine = parts.joined(separator: " · ")
        screen = .ready
    }

    /// MD2: the release the user picked.
    func useChosenRelease() {
        guard screen == .choosing, candidates.indices.contains(chosen) else { return }
        let id = candidates[chosen].id
        let discID = handEntry.discID ?? ""
        let count = tracks.count
        let gen = generation
        screen = .reading
        lookingUp = true
        discLine = "\(trackNumber(tracks.count)) tracks · \(clock(samples: totalSamples)) · fetching the release"
        worker.async {
            RipModel.fetch(id, discID: discID, trackCount: count, gen: gen, model: self)
        }
    }

    /// MD3: CD-Text if the disc has it, otherwise blank fields.
    func enterByHand() {
        lookingUp = false
        album = handEntry
        discLine = "Ready · " + (handEntry.source == .cdText ? "CD-Text" : "Enter the fields")
        screen = .ready
    }

    // MARK: - Editing (MD4, OUT4): fields change the tags and the names together

    var editable: Bool { screen == .ready || screen == .choosing || screen == .reading }

    var albumArtist: String {
        get { album.albumArtist }
        set {
            let old = album.albumArtist
            album.albumArtist = newValue
            album.albumArtistForFolder = newValue
            for i in album.tracks.indices where album.tracks[i].artist == old || album.tracks[i].artist.isEmpty {
                album.tracks[i].artist = newValue
            }
        }
    }

    var year: String {
        get { album.originalYear }
        set {
            album.originalYear = newValue
            if !album.originalDate.hasPrefix(newValue) { album.originalDate = newValue }
        }
    }

    func title(_ n: Int) -> String { album.track(n)?.title ?? "" }

    func setTitle(_ n: Int, _ value: String) {
        if let i = album.tracks.firstIndex(where: { $0.number == n }) { album.tracks[i].title = value }
        else { album.tracks.append(TrackMetadata(number: n, title: value, artist: album.albumArtist)) }
    }

    func trackArtist(_ n: Int) -> String { album.track(n)?.artist ?? album.albumArtist }

    func setTrackArtist(_ n: Int, _ value: String) {
        if let i = album.tracks.firstIndex(where: { $0.number == n }) { album.tracks[i].artist = value }
        else { var t = TrackMetadata(number: n, title: "", artist: value); t.artist = value; album.tracks.append(t) }
    }

    /// Each row's artist as a field of its own, for an album whose track artists differ or are to (MD4).
    var showTrackArtists = false

    var trackArtistsDiffer: Bool { Naming.trackArtistsDiffer(tracks.map { trackArtist($0.number) }) }

    /// The folder the rip will make, live as the fields change (OUT4); after the rip, the one it made.
    var folderName: String {
        if let url = report?.albumFolder { return url.lastPathComponent }
        let name = AlbumNames.folder(album)
        return album.discTotal > 1 ? name + "/" + Naming.discFolder(album.discNumber) : name
    }

    /// MD7: an image dropped on the cover, before or after the rip.
    func dropCover(_ data: Data) {
        let albumFolder = report?.albumFolder
        Task.detached {
            guard let prepared = try? CoverArt.prepare(data) else { return }
            if let albumFolder { try? prepared.jpeg.write(to: albumFolder.appendingPathComponent(Naming.coverFileName), options: .atomic) }
            let image = NSImage(data: prepared.jpeg)
            await MainActor.run { [weak self] in
                self?.cover = prepared
                self?.coverImage = image
            }
        }
    }

    // MARK: - Ripping (RP1-RP16)

    var canRip: Bool { screen == .ready && discOpen }

    func rip(choice: ExistingAlbumChoice = .ask) {
        guard canRip else { return }
        let album = self.album, cover = self.cover, location = config.effectiveRipLocation, eject = config.effectiveEject
        let handle = self.handle
        let names = AlbumNames.folder(album)
        screen = .ripping
        report = nil
        finishing = false
        stage = "Starting · AccurateRip"
        map = DiscReadMap(lengths: Dictionary(uniqueKeysWithValues: tracks.map { ($0.number, $0.length) }))
        rows = Dictionary(uniqueKeysWithValues: tracks.map { ($0.number, RowState.waiting) })
        started = Date()
        elapsed = 0
        speedSamples = []
        speed = 0
        startClock()
        status.ripStarted()
        let reporter = makeReporter()
        worker.async {
            guard let disc = handle.disc else { return }
            let root: URL, placement: Placement
            do {
                root = try RipLocation.check(location)
                let needed = disc.xld.totalFrames * 4
                if let short = RipLocation.shortfall(at: root, needed: needed) {
                    throw RipError(String(format: "Not enough room in %@: the disc needs %.0f MB; free %.0f MB more.", root.path, Double(needed) / 1e6, Double(short) / 1e6))
                }
                do {
                    placement = try Placement.plan(root: root, albumFolderName: names, disc: album.discNumber, discTotal: album.discTotal, choice: choice)
                } catch where choice == .ask && Placement.findAlbumFolder(in: root, named: names) != nil {
                    onMain { self.ripStopped(); self.askExisting = names }
                    return
                }
            } catch {
                onMain { self.ripStopped(); self.problem = "\(error)" }
                return
            }
            BinXLDResetCancel()
            let awake = StayAwake(reason: "Bin is ripping a CD")
            defer { awake.release() }
            do {
                let report = try Ripper(disc: disc, reporter: reporter).rip(album: album, placement: placement, cover: cover, options: RipOptions())
                let ejectNow = eject && !report.cancelled
                if !report.cancelled { handle.close(eject: ejectNow) }
                onMain { self.ripFinished(report, ejected: ejectNow) }
            } catch {
                onMain { self.ripStopped(); self.problem = "\(error)" }
            }
        }
    }

    private func makeReporter() -> AppReporter {
        AppReporter(onRead: { [weak self] in self?.apply($0) },
                    onTrackRead: { [weak self] in self?.trackRead($0) },
                    onLine: { [weak self] in self?.engineSaid($0) })
    }

    private func engineSaid(_ line: String) {
        if line.hasPrefix("AccurateRip") { stage = "Starting · " + (line.contains("disc found") ? "AccurateRip has this disc" : "not in AccurateRip") }
    }

    /// One block read (B6, B7).
    private func apply(_ p: ReadProgress) {
        if currentTrack != p.track || currentPass != p.pass {
            if let prev = currentTrack, prev != p.track, case .reading = rows[prev] { rows[prev] = .waiting }
            currentTrack = p.track
            currentPass = p.pass
            rows[p.track] = .reading(p.pass)
            speedSamples = []
        }
        map.apply(p)
        currentDone = p.done
        let now = Date()
        speedSamples.append((now, p.done))
        speedSamples.removeAll { now.timeIntervalSince($0.0) > 4 }
        if let first = speedSamples.first, now.timeIntervalSince(first.0) > 0.5 {
            speed = Double(p.done - first.1) / now.timeIntervalSince(first.0) / 44_100
        }
        status.progress(Double(map.done) / Double(max(1, map.total)))
        if p.done >= p.total, p.pass == .copy { finishing = false }
    }

    private func trackRead(_ r: TrackReadResult) {
        rows[r.track] = .read(r.facts)
        if currentTrack == r.track {
            currentTrack = nil
            // Between tracks XLD checks the one just read and seeks; say so rather than fall back to the start line.
            stage = "Track \(trackNumber(r.track)) " + (r.pass == .copy ? "read" : "read twice") + " · \(reReads) re-read\(reReads == 1 ? "" : "s")"
        }
    }

    /// Seconds left: the copy still to read at the rip's own pace so far.
    var timeLeft: Double? {
        guard let started, map.done > 0 else { return nil }
        let rate = Double(map.done) / Date().timeIntervalSince(started)
        return rate > 0 ? Double(map.total - map.done) / rate : nil
    }

    private func startClock() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { [weak self] in
                guard let self, let started = self.started else { return }
                self.elapsed = Date().timeIntervalSince(started)
            }
        }
    }

    private func stopClock() {
        timer?.invalidate()
        timer = nil
        if let started { elapsed = Date().timeIntervalSince(started) }
    }

    private func ripStopped() {
        stopClock()
        currentTrack = nil
        screen = .ready
        status.ripEnded(nil)
    }

    private func ripFinished(_ r: RipReport, ejected: Bool) {
        stopClock()
        currentTrack = nil
        if r.cancelled {
            screen = .ready
            discLine = "Cancelled · nothing was put under the album's name"
            rows = Dictionary(uniqueKeysWithValues: tracks.map { ($0.number, RowState.waiting) })
            map = DiscReadMap(lengths: Dictionary(uniqueKeysWithValues: tracks.map { ($0.number, $0.length) }))
            status.ripEnded(nil)
            return
        }
        report = r
        discOpen = false
        for t in r.tracks { rows[t.number] = .outcome(t.verdict, t.facts) }
        self.ejected = ejected
        screen = .done
        status.ripEnded(DoneSummary(model: self))
    }

    func cancel() {
        guard screen == .ripping else { return }
        stage = "Cancelling"
        BinXLDRequestCancel()
    }

    // MARK: - Re-rip one track (RP7)

    var suspectTracks: [Int] {
        guard let report else { return [] }
        return report.tracks.filter { $0.verdict.outcome == .suspect }.map(\.number)
    }

    func rerip(_ n: Int) {
        guard screen == .done, let report, let folder = report.discFolder else { return }
        guard let device, !ejected else {
            pendingRerip = n
            return
        }
        let handle = self.handle, eject = config.effectiveEject
        let previous = map.tracks[n], previousRow = rows[n]
        reripping = n
        pendingRerip = nil
        map.tracks[n]?.restart()
        rows[n] = .reading(.copy)
        screen = .ripping
        stage = "Re-rip · track \(trackNumber(n))"
        started = Date()
        elapsed = 0
        startClock()
        status.ripStarted()
        let reporter = makeReporter()
        worker.async {
            do {
                if handle.disc == nil { handle.disc = try OpenDisc(device: device) }
                guard let disc = handle.disc else { return }
                BinXLDResetCancel()
                let awake = StayAwake(reason: "Bin is ripping a CD")
                defer { awake.release() }
                let result = try Ripper(disc: disc, reporter: reporter).rerip(discFolder: folder, track: n, options: RipOptions())
                handle.close(eject: eject)
                onMain { self.reripFinished(result, ejected: eject, previous: previous, previousRow: previousRow) }
            } catch {
                handle.close(eject: false)
                onMain {
                    self.map.tracks[n] = previous
                    self.rows[n] = previousRow
                    self.reripping = nil
                    self.stopClock()
                    self.screen = .done
                    self.problem = BinXLDCancelRequested() ? nil : "\(error)"
                    self.status.ripEnded(nil)
                }
            }
        }
    }

    private func reripFinished(_ r: Ripper.ReripResult, ejected: Bool, previous: TrackReadMap?, previousRow: RowState?) {
        stopClock()
        reripping = nil
        currentTrack = nil
        guard var report else { return }
        if let i = report.tracks.firstIndex(where: { $0.number == r.number }) {
            if r.replaced {
                report.tracks[i].verdict = r.new
                report.tracks[i].facts = r.facts
                rows[r.number] = .outcome(r.new, r.facts)
            } else {
                map.tracks[r.number] = previous
                rows[r.number] = previousRow
            }
        }
        report.album = Outcomes.album(report.tracks.map(\.verdict.outcome))
        report.albumFolder = r.albumFolder
        let discName = report.discFolder?.lastPathComponent
        report.discFolder = report.discFolder?.lastPathComponent.hasPrefix("Disc ") == true
            ? r.albumFolder.appendingPathComponent(discName ?? "") : r.albumFolder
        self.report = report
        self.ejected = ejected
        lastRerip = r
        screen = .done
        status.ripEnded(DoneSummary(model: self))
    }

    var lastRerip: Ripper.ReripResult?

    // MARK: - Eject, Finder, the rip location

    var canEject: Bool { device != nil && screen != .ripping && !ejected }

    func eject() {
        guard canEject, let device else { return }
        let handle = self.handle
        discOpen = false
        worker.async {
            if handle.disc != nil { handle.close(eject: true) } else { SystemDrive.eject(device) }
        }
    }

    func showInFinder() {
        guard let url = report?.albumFolder else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// OUT1: another folder, checked off the main thread; never the library.
    func setRipLocation(_ url: URL) {
        Task.detached {
            do {
                let checked = try RipLocation.check(url.path)
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.config.ripLocation = checked.path
                    try? self.config.save()
                }
            } catch {
                await MainActor.run { [weak self] in self?.problem = "\(error)" }
            }
        }
    }

    func setEject(_ on: Bool) {
        config.ejectWhenDone = on
        try? config.save()
    }

    func chooseRipLocation() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Rip Here"
        panel.message = "Bin puts each album it rips in this folder. Not the music library: Blit moves albums there."
        panel.directoryURL = ripLocation
        panel.begin { response in
            MainActor.assumeIsolated { [weak self] in
                if response == .OK, let url = panel.url { self?.setRipLocation(url) }
            }
        }
    }
}

/// The finished album in words (W1, W2), for the instrument and the notification.
struct DoneSummary {
    var outcome: Outcome
    var line: String
    var title: String
    var body: String

    @MainActor init(model m: RipModel) {
        let r = m.report
        let tracks = r?.tracks ?? []
        outcome = r?.album ?? .suspect
        let name = [m.album.albumArtist, m.album.album].filter { !$0.isEmpty }.joined(separator: " · ")
        title = name.isEmpty ? "Bin" : name
        let count = "\(trackNumber(tracks.count)) tracks"
        switch outcome {
        case .accurate:
            let least = tracks.map { $0.facts.accurateRipConfidence }.min() ?? 0
            line = "\(count) · confidence \(least) or better · \(m.reReads) re-read\(m.reReads == 1 ? "" : "s") · \(clock(m.elapsed))"
            body = "\(tracks.count) tracks, every one matching AccurateRip (confidence \(least) or better)."
        case .consistent:
            let accurate = tracks.filter { $0.verdict.outcome == .accurate }.count
            let notIn = tracks.allSatisfy { $0.facts.accurateRipStatus == 1 || $0.facts.accurateRipStatus == 0 }
            line = (accurate > 0 ? "\(accurate) accurate · " : notIn ? "not in AccurateRip · " : "")
                + "read twice, both reads agree · \(clock(m.elapsed))"
            body = "\(tracks.count) tracks" + (accurate > 0 ? ", \(accurate) matching AccurateRip;" : ",") + " the rest read twice, both reads agree. Not proven by AccurateRip."
        case .suspect:
            let bad = tracks.filter { $0.verdict.outcome == .suspect }
            let which = bad.count == 1 ? "Track \(trackNumber(bad[0].number))" : "Tracks " + bad.map { trackNumber($0.number) }.joined(separator: ", ")
            // Each track's own reason, most serious first: two SUSPECT tracks can be SUSPECT for different reasons
            // (the second test disc: track 4's reads disagree, track 7's agree but miss AccurateRip).
            func reason(_ t: TrackReport) -> String {
                let n = Int(t.facts.skipped) + Int(t.facts.inconsistency)
                if n > 0 { return "\(n) sector\(n == 1 ? "" : "s") unresolved" }
                if t.facts.testCRC32 != nil, t.facts.testCRC32 != t.facts.crc32 { return "two reads disagree" }
                if t.facts.accurateRipMismatch { return "no AccurateRip match" }
                return t.verdict.reasons.first ?? "not proven"
            }
            var reasons: [String] = []
            for t in bad where !reasons.contains(reason(t)) { reasons.append(reason(t)) }
            let why = reasons.count == 1 ? reasons[0] + " · clean the disc and re-rip" : reasons.joined(separator: ", ")
            line = "\(which) · \(why)"
            body = bad.map { "Track \(trackNumber($0.number)) SUSPECT: " + $0.verdict.reasons.joined(separator: "; ") + "." }.joined(separator: " ")
                + " The folder is marked [SUSPECT]."
        }
    }
}
