#!/usr/bin/env swift
import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-icon.swift <output.icns>\n", stderr)
    exit(1)
}

let outputICNSPath = CommandLine.arguments[1]
let tempIconset = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("Reicast-\(UUID().uuidString).iconset")

try FileManager.default.createDirectory(at: tempIconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tempIconset) }

func renderIcon(pixelSize: Int) -> Data? {
    let size = CGFloat(pixelSize)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current = ctx

    let rect = NSRect(x: 0, y: 0, width: size, height: size)
    let pad = size * 0.09
    let cardRect = rect.insetBy(dx: pad, dy: pad)
    let radius = cardRect.width * 0.225

    // Background gradient (deep charcoal -> midnight slate with vibrant coral-red accent glow)
    let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: radius, yRadius: radius)
    let bgGradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.14, green: 0.14, blue: 0.18, alpha: 1.0),
        NSColor(calibratedRed: 0.08, green: 0.08, blue: 0.11, alpha: 1.0)
    ])
    bgGradient?.draw(in: cardPath, angle: -90)

    // Diagonal coral/amber beam inspired by fast launcher aesthetics
    NSGraphicsContext.current?.saveGraphicsState()
    cardPath.addClip()

    let beamPath = NSBezierPath()
    beamPath.move(to: NSPoint(x: cardRect.minX, y: cardRect.minY + cardRect.height * 0.15))
    beamPath.line(to: NSPoint(x: cardRect.maxX, y: cardRect.maxY - cardRect.height * 0.05))
    beamPath.line(to: NSPoint(x: cardRect.maxX, y: cardRect.maxY - cardRect.height * 0.45))
    beamPath.line(to: NSPoint(x: cardRect.minX, y: cardRect.minY - cardRect.height * 0.20))
    beamPath.close()

    let accentGrad = NSGradient(colors: [
        NSColor(calibratedRed: 0.96, green: 0.29, blue: 0.36, alpha: 0.32),
        NSColor(calibratedRed: 1.00, green: 0.52, blue: 0.26, alpha: 0.12)
    ])
    accentGrad?.draw(in: beamPath, angle: 35)

    // Crisp lightning / search glyph in center
    let bolt = NSBezierPath()
    let cx = rect.midX
    let cy = rect.midY
    let s = cardRect.width * 0.30

    bolt.move(to: NSPoint(x: cx + s * 0.14, y: cy + s * 0.92))
    bolt.line(to: NSPoint(x: cx - s * 0.62, y: cy + s * 0.04))
    bolt.line(to: NSPoint(x: cx - s * 0.04, y: cy + s * 0.04))
    bolt.line(to: NSPoint(x: cx - s * 0.18, y: cy - s * 0.92))
    bolt.line(to: NSPoint(x: cx + s * 0.62, y: cy - s * 0.02))
    bolt.line(to: NSPoint(x: cx + s * 0.04, y: cy - s * 0.02))
    bolt.close()

    let boltGrad = NSGradient(colors: [
        NSColor(calibratedRed: 1.0, green: 0.44, blue: 0.38, alpha: 1.0),
        NSColor(calibratedRed: 0.93, green: 0.24, blue: 0.38, alpha: 1.0)
    ])
    boltGrad?.draw(in: bolt, angle: -65)

    NSGraphicsContext.current?.restoreGraphicsState()

    // Subtle glass rim
    let borderPath = NSBezierPath(roundedRect: cardRect.insetBy(dx: size * 0.006, dy: size * 0.006), xRadius: radius, yRadius: radius)
    NSColor.white.withAlphaComponent(0.18).setStroke()
    borderPath.lineWidth = max(1.0, size * 0.012)
    borderPath.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in specs {
    guard let png = renderIcon(pixelSize: px) else {
        fputs("Failed rendering \(filename)\n", stderr)
        exit(1)
    }
    try png.write(to: tempIconset.appendingPathComponent(filename))
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", tempIconset.path, "-o", outputICNSPath]
try proc.run()
proc.waitUntilExit()
exit(proc.terminationStatus)
