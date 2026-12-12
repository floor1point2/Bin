// bin: Bin's command-line tool (PRD T2). Spikes V1 and V2.
//
//   bin drive [--device /dev/diskN] [--no-cache]
//   bin rip --offset <n> --out <folder> [--device /dev/diskN] [--retries <n>]
//           [--tracks 1,2,...] [--no-accuraterip]
//
// The rip sequence here is new code. Its order follows XLD r663's
// XLDController -readPreGapOfDisc: and -beginDecode: and XLDConverterTask
// -convert; the reading, re-reading, checksums and AccurateRip checks are
// XLD's, reached through BinXLD (Sources/XLDCore/Bin).

import Foundation
import IOKit
import IOKit.storage
import XLDCore

setvbuf(stdout, nil, _IOLBF, 0)

struct CLIError: Error, CustomStringConvertible {
    let description: String
    init(_ d: String) { description = d }
}

func eprint(_ s: String) {
    FileHandle.standardError.write((s + "\n").data(using: .utf8)!)
}

// MARK: - Arguments

struct Args {
    var command = ""
    var options: [String: String] = [:]
    var flags: Set<String> = []

    init(_ argv: [String]) throws {
        var it = argv.dropFirst().makeIterator()
        guard let cmd = it.next() else { throw CLIError(Args.usage) }
        command = cmd
        let valued: Set<String> = ["--offset", "--out", "--device", "--retries", "--tracks"]
        while let a = it.next() {
            if valued.contains(a) {
                guard let v = it.next() else { throw CLIError("\(a) needs a value") }
                options[a] = v
            } else if a.hasPrefix("--") {
                flags.insert(a)
            } else {
                throw CLIError("Unexpected argument: \(a)\n\n\(Args.usage)")
            }
        }
    }

    static let usage = """
    usage:
      bin drive [--device /dev/diskN] [--no-cache]
      bin rip --offset <n> --out <folder> [--device /dev/diskN] [--retries <n>]
              [--tracks 1,2,...] [--no-accuraterip]
    """
}

// MARK: - The drive

/// BSD names of whole optical media (IOCDMedia) currently present.
func cdMediaDevices() -> [String] {
    var iter: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(kIOCDMediaClass), &iter) == KERN_SUCCESS else { return [] }
    defer { IOObjectRelease(iter) }
    var out: [String] = []
    while case let obj = IOIteratorNext(iter), obj != 0 {
        if let name = IORegistryEntryCreateCFProperty(obj, kIOBSDNameKey as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String {
            out.append("/dev/" + name)
        }
        IOObjectRelease(obj)
    }
    return out
}

func resolveDevice(_ args: Args) throws -> String {
    if let d = args.options["--device"] { return d }
    let found = cdMediaDevices()
    guard let first = found.first else { throw CLIError("No audio CD found. Insert a disc in the SuperDrive.") }
    if found.count > 1 { throw CLIError("More than one disc found (\(found.joined(separator: ", "))); pass --device.") }
    return first
}

@discardableResult
func run(_ path: String, _ args: [String]) -> (Int32, String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = pipe
    do { try p.run() } catch { return (-1, "\(error)") }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: data, as: UTF8.self))
}

/// XLD unmounts the disc before reading it (XLDOpticalDriveManager), so
/// nothing else reads the drive during the rip, and mounts it again after.
func unmount(_ device: String) throws {
    let (status, out) = run("/usr/sbin/diskutil", ["unmountDisk", device])
    if status != 0 { throw CLIError("Could not unmount \(device): \(out.trimmingCharacters(in: .whitespacesAndNewlines))") }
}

func remount(_ device: String) {
    run("/usr/sbin/diskutil", ["mountDisk", device])
}

func openDisc(_ device: String) throws -> BinXLDDisc {
    try unmount(device)
    do {
        return try BinXLDDisc(device: device)
    } catch {
        remount(device)
        throw error
    }
}

// MARK: - Formatting

func msf(_ frames: Int64) -> String {
    let min = frames / 44100 / 60
    var f = frames - min * 44100 * 60
    let sec = f / 44100
    f -= sec * 44100
    return String(format: "%02lld:%02lld:%02lld", min, sec, f * 75 / 44100)
}

func hex(_ v: UInt32) -> String { String(format: "%08X", v) }

func printTOC(_ tracks: [BinXLDTrack]) {
    print("     Track |   Start  |  Length  | Gap      | Start sector | Type")
    for t in tracks {
        print(String(format: "      %3d  | %@ | %@ | %@ |   %7lld    | %@%@%@",
                     t.number, msf(t.index), msf(t.frames), msf(t.gap), t.index / 588,
                     t.isAudio ? "audio" : "data",
                     t.preEmphasis ? ", pre-emphasis" : "",
                     t.isrc.map { ", ISRC \($0)" } ?? ""))
    }
}

// MARK: - AccurateRip

/// The AccurateRip database URL for the disc. Ported line for line from
/// XLDCueParser -accurateRipData (r663), with every track enabled.
func accurateRipURL(tracks: [BinXLDTrack], totalFrames: Int64) -> URL {
    var discId1: UInt32 = 0, discId2: UInt32 = 0, cddbDiscId: UInt32 = 0
    let totalTrack = tracks.count
    var totalAudioTrack = tracks.count
    if let last = tracks.last, !last.isAudio { totalAudioTrack -= 1 }
    for (i, t) in tracks.enumerated() {
        let trackOffset = UInt32(t.index / 588)
        if i < totalAudioTrack {
            discId1 &+= trackOffset
            discId2 &+= (trackOffset != 0 ? trackOffset : 1) &* UInt32(i + 1)
        }
        var r: UInt32 = 0
        var n = trackOffset / 75 + 2
        while n > 0 { r += n % 10; n /= 10 }
        cddbDiscId &+= r
    }
    let leadOut = UInt32(totalFrames / 588)
    discId1 &+= leadOut
    discId2 &+= leadOut &* UInt32(totalAudioTrack + 1)
    let firstIndexSeconds = UInt32(tracks[0].index / 588 / 75)
    cddbDiscId = ((cddbDiscId % 255) << 24) | ((leadOut / 75 - firstIndexSeconds) << 8) | UInt32(totalTrack)
    let s = String(format: "http://www.accuraterip.com/accuraterip/%01x/%01x/%01x/dBAR-%03d-%08x-%08x-%08x.bin",
                   discId1 & 0xF, discId1 >> 4 & 0xF, discId1 >> 8 & 0xF, totalAudioTrack, discId1, discId2, cddbDiscId)
    return URL(string: s)!
}

// MARK: - Proof after encoding (spike version of PRD RP13)

/// CRC-32 (IEEE, as XLDTrackValidator computes it) of the PCM a FLAC file
/// decodes to, as 16-bit little-endian interleaved samples. Uses Homebrew's
/// flac for the spike.
func decodedCRC32(of path: String) -> UInt32? {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/flac")
    p.arguments = ["-d", "-c", "-s", "--force-raw-format", "--endian=little", "--sign=signed", path]
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return nil }
    var crc = CRC32()
    let h = pipe.fileHandleForReading
    while true {
        let chunk = h.readData(ofLength: 1 << 20)
        if chunk.isEmpty { break }
        crc.update(chunk)
    }
    p.waitUntilExit()
    return p.terminationStatus == 0 ? crc.value : nil
}

struct CRC32 {
    static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
        return c
    }
    private var crc: UInt32 = 0xFFFF_FFFF
    mutating func update(_ data: Data) {
        data.withUnsafeBytes { (buf: UnsafeRawBufferPointer) in
            for b in buf { crc = CRC32.table[Int((crc ^ UInt32(b)) & 0xFF)] ^ (crc >> 8) }
        }
    }
    var value: UInt32 { crc ^ 0xFFFF_FFFF }
}

// MARK: - Commands

func driveCommand(_ args: Args) throws {
    let device = try resolveDevice(args)
    let disc = try openDisc(device)
    defer { disc.close(); remount(device) }
    print("Device     : \(device)")
    print("Vendor     : \(disc.vendor)")
    print("Product    : \(disc.product)")
    print("Firmware   : \(disc.revision)")
    print("Media type : \(disc.mediaType)")
    print("Used drive : \(disc.driveString)")
    let tracks = disc.readTracks(withSubchannel: false)
    print("Disc       : \(tracks.count) tracks, \(msf(disc.totalFrames))")
    if args.flags.contains("--no-cache") { return }
    // XLD opens its own descriptor for the measurement; close ours first.
    disc.close()
    print("\nXLD drive cache analysis (this reads the disc for a few minutes)...")
    let started = Date()
    let a = BinXLDDisc.analyzeCache(forDevice: device)
    print("Return code             : \(a.returnCode)")
    print("Has cache               : \(a.hasCache ? "yes" : "no")")
    print("Cache size              : \(a.cacheSectors) sectors (\(a.cacheSectors * 2352 / 1024) KB)")
    print("Backseek flushes cache  : \(a.backseekFlushCapable == 1 ? "yes" : a.backseekFlushCapable == 0 ? "no" : "unknown")")
    print("Took                    : \(Int(Date().timeIntervalSince(started))) s")
    print("\n" + a.summary)
}

func ripCommand(_ args: Args) throws {
    guard let offsetStr = args.options["--offset"], let offset = Int32(offsetStr) else {
        throw CLIError("--offset <n> is required: the drive's read offset is not yet calibrated (PRD DR3).")
    }
    guard let outArg = args.options["--out"] else { throw CLIError("--out <folder> is required.") }
    let outDir = URL(fileURLWithPath: outArg).standardizedFileURL.path
    if outDir.hasPrefix("/Volumes/Roon") { throw CLIError("Refusing to write into the music library (\(outDir)).") }
    let retries = Int32(args.options["--retries"] ?? "20") ?? 20
    let fm = FileManager.default
    try fm.createDirectory(atPath: outDir, withIntermediateDirectories: true)

    let device = try resolveDevice(args)
    let disc = try openDisc(device)
    defer { disc.close(); remount(device) }

    print("Used drive : \(disc.driveString)")
    print("Media type : \(disc.mediaType)")
    print("Device     : \(device)")
    print("\nReading the table of contents, ISRCs and pregaps...")
    let tracks = disc.readTracks(withSubchannel: true)
    printTOC(tracks)
    if let mcn = disc.mcn { print("MCN: \(mcn)") }

    var wanted = Set(tracks.filter { $0.isAudio }.map { Int($0.number) })
    if let list = args.options["--tracks"] {
        wanted = Set(list.split(separator: ",").compactMap { Int($0) })
    }

    // AccurateRip, before the rip (XLDController -beginDecode: waits for it).
    if !args.flags.contains("--no-accuraterip") {
        let url = accurateRipURL(tracks: tracks, totalFrames: disc.totalFrames)
        print("\nAccurateRip: \(url.lastPathComponent)")
        let state = disc.loadAccurateRip(from: url, timeout: 30)
        print("AccurateRip: " + ["network error", "no answer", "disc found", "disc not found"][Int(state)])
    }

    disc.prepareRip(withOffset: offset, retryCount: retries, checkInconsistency: true, trustARResult: true,
                    logFileName: "rip.log", title: "Audio CD", artist: "Unknown Artist")
    print("\nRipper mode: CDParanoia III 10.2 · offset \(offset) · max retries \(retries) · gaps appended to the previous track")

    var failed: [Int] = []
    var crcMismatch: [Int] = []
    var decoded: [Int: UInt32] = [:]
    let started = Date()
    for (i, t) in tracks.enumerated() where t.isAudio && wanted.contains(Int(t.number)) {
        // XLDController -beginDecode:, extraction mode 0.
        var actualIndex = t.index
        var actualLength = t.frames
        if i == 0 && t.gap != 0 {
            actualLength = t.index + t.frames   // hidden track one audio stays in track 1
            actualIndex = 0
        }
        if i < tracks.count - 1 { actualLength += tracks[i + 1].gap }

        let path = (outDir as NSString).appendingPathComponent(String(format: "%02d.flac", t.number))
        if fm.fileExists(atPath: path) { throw CLIError("\(path) already exists; Bin never overwrites.") }
        let trackStart = Date()
        var lastShown = -1
        do {
            try disc.ripTrack(t.number, index: actualIndex, length: actualLength, toFile: path, testMode: false,
                              compressionLevel: 8, verifyEncoding: true) { fraction in
                let pct = Int(fraction * 100)
                if pct != lastShown {
                    lastShown = pct
                    FileHandle.standardError.write(String(format: "\rTrack %02d  %3d%%", t.number, pct).data(using: .utf8)!)
                }
            }
        } catch {
            FileHandle.standardError.write("\n".data(using: .utf8)!)
            eprint("Track \(t.number): \(error.localizedDescription)")
            failed.append(Int(t.number))
            continue
        }
        FileHandle.standardError.write("\r".data(using: .utf8)!)
        let r = disc.result(forTrack: t.number)
        let d = decodedCRC32(of: path)
        decoded[Int(t.number)] = d
        if d != r.crc32 { crcMismatch.append(Int(t.number)) }
        print(String(format: "Track %02d  %@  CRC32 %@  decoded %@  AR v1 %@ v2 %@  %@  errors %d  %.0fs",
                     t.number, msf(actualLength), hex(r.crc32), d.map(hex) ?? "????????",
                     hex(r.accurateRipV1), hex(r.accurateRipV2), r.accurateRipStatusName,
                     r.readErrors + r.skipped, Date().timeIntervalSince(trackStart)))
    }

    disc.saveLog()
    print("\nLog: \((outDir as NSString).appendingPathComponent("rip.log"))")
    print("Took \(Int(Date().timeIntervalSince(started))) s")
    if !crcMismatch.isEmpty { eprint("Decoded FLAC does not match the CRC of the audio read on tracks \(crcMismatch).") }
    if !failed.isEmpty || !crcMismatch.isEmpty { exit(1) }
}

do {
    let args = try Args(CommandLine.arguments)
    switch args.command {
    case "drive": try driveCommand(args)
    case "rip": try ripCommand(args)
    default: throw CLIError(Args.usage)
    }
} catch {
    eprint("bin: \(error)")
    exit(2)
}
