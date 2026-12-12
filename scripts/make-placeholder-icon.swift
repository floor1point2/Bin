// A placeholder app icon (PRD B11: the real art is still to be drawn by the family's recipe). Near-black fill and
// the window's 13×13 pixel disc in the off grey with the accent's lamp at its centre, flat, no glass. Writes
// Bin/Assets.xcassets/AppIcon.appiconset.
//   swift scripts/make-placeholder-icon.swift
import AppKit

let disc = ["....#####....", "..##.....##..", ".#.........#.", ".#.........#.", "#.....#.....#",
            "#....#.#....#", "#...#...#...#", "#....#.#....#", "#.....#.....#", ".#.........#.",
            ".#.........#.", "..##.....##..", "....#####...."]
let out = URL(fileURLWithPath: "Bin/Assets.xcassets/AppIcon.appiconset")
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
var images: [[String: String]] = []
for (size, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let px = size * scale
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    let inset = s * 0.1, body = s - 2 * inset
    NSColor(white: 0.03, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: inset, y: inset, width: body, height: body), xRadius: body * 0.225, yRadius: body * 0.225).fill()
    let cell = (body * 0.62 / 13).rounded(.down) > 0 ? (body * 0.62 / 13).rounded(.down) : body * 0.62 / 13
    let origin = (s - cell * 13) / 2
    for (y, row) in disc.enumerated() {
        for (x, ch) in row.enumerated() where ch == "#" {
            NSColor(white: 0.55, alpha: 1).setFill()
            NSRect(x: origin + CGFloat(x) * cell, y: s - origin - CGFloat(y + 1) * cell, width: cell, height: cell).fill()
        }
    }
    NSColor(red: 0xFC / 255, green: 0xCD / 255, blue: 0x03 / 255, alpha: 1).setFill()
    NSRect(x: origin + 5 * cell, y: s - origin - 8 * cell, width: 3 * cell, height: 3 * cell).fill()
    NSGraphicsContext.restoreGraphicsState()
    let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
    try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
    images.append(["idiom": "mac", "size": "\(size)x\(size)", "scale": "\(scale)x", "filename": name])
}
let contents: [String: Any] = ["images": images, "info": ["version": 1, "author": "xcode"]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys]).write(to: out.appendingPathComponent("Contents.json"))
try #"{"info":{"author":"xcode","version":1}}"#.write(to: out.deletingLastPathComponent().appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
print("wrote \(out.path)")
