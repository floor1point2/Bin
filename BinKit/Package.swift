// swift-tools-version: 6.0
//
// BinKit: the engine of Bin.
//
// XLDCore is XLD r663's ripping core (vendored, PRD "The ripping core") plus
// Bin's own Objective-C bridge (Sources/XLDCore/Bin and include/). The XLD
// files are compiled as they were written: Objective-C with manual
// retain/release (no ARC), with XLD's prefix header forced in (CR1).
//
// libFLAC comes from Homebrew for the V1/V2 spikes only; the PRD (T7) builds
// it from source later.

import PackageDescription
import Foundation

let packageDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
let xldCore = "\(packageDir)/Sources/XLDCore"
let homebrew = "/opt/homebrew"

let package = Package(
    name: "BinKit",
    platforms: [.macOS("27.0")],
    products: [
        .library(name: "XLDCore", targets: ["XLDCore"]),
        .executable(name: "bin", targets: ["bin"]),
    ],
    targets: [
        .target(
            name: "XLDCore",
            path: "Sources/XLDCore",
            exclude: [
                // #imported by XLDCDDARipper.m, not compiled on its own (as in XLD).
                "paranoia/cachetest.c",
                "paranoia/Makefile.in",
                "paranoia/overlapdef.txt",
                // Forced in with -include below, not a source file.
                "XLD_Prefix.pch",
                // Vendored but not built: they read cue sheets and multi-file
                // disc layouts through XLD's decoder plug-ins (XLDecoderCenter),
                // which Bin does not keep. Ripping never calls them; the rip's
                // cue sheet is written by XLDTrackListUtil (XLDCustomClasses).
                "XLDCueParser.m",
                "XLDCueParser.h",
                "XLDDiscLayout.m",
                "XLDDiscLayout.h",
            ],
            publicHeadersPath: "include",
            cSettings: [
                .headerSearchPath("."),
                .unsafeFlags([
                    "-include", "\(xldCore)/XLD_Prefix.pch",
                    "-fno-objc-arc",
                ]),
            ],
            linkerSettings: [
                .linkedFramework("Cocoa"),
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation"),
            ]
        ),
        // XLD's FLAC encoder. XLD built it as a separate plug-in bundle with
        // its own prefix header (which defines XLDFormat again), so it is its
        // own target here too, and the core reaches it by class name, as XLD
        // reached its plug-ins.
        .target(
            name: "XLDFlacOutput",
            path: "Sources/XLDFlacOutput",
            exclude: ["XLDFlacOutput_Prefix.pch"],
            publicHeadersPath: "include",
            cSettings: [
                .unsafeFlags([
                    "-include", "\(packageDir)/Sources/XLDFlacOutput/XLDFlacOutput_Prefix.pch",
                    "-fno-objc-arc",
                    "-I\(homebrew)/include",
                ]),
            ],
            linkerSettings: [
                .linkedFramework("Cocoa"),
                .linkedLibrary("FLAC"),
                .unsafeFlags(["-L\(homebrew)/lib"]),
            ]
        ),
        .executableTarget(
            name: "bin",
            dependencies: ["XLDCore", "XLDFlacOutput"],
            path: "Sources/bin",
            linkerSettings: [
                // Gives the tool a bundle version, which XLD's log header and
                // FLAC ENCODER tag read from the main bundle, and an ATS
                // exception for AccurateRip's plain-HTTP database.
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "\(packageDir)/Sources/bin/Info.plist",
                ]),
            ]
        ),
    ]
)
