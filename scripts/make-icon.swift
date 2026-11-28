#!/usr/bin/env swift
// Generates packaging/AppIcon.icns — a line-art wine glass on a wine-red tile.
// Run: swift scripts/make-icon.swift
import AppKit
import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconset = root.appendingPathComponent("packaging/AppIcon.iconset", isDirectory: true)
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

_ = NSApplication.shared

let backgroundTop = NSColor(calibratedRed: 0.42, green: 0.05, blue: 0.12, alpha: 1)
let backgroundBottom = NSColor(calibratedRed: 0.10, green: 0.02, blue: 0.04, alpha: 1)
let cream = NSColor(calibratedRed: 0.99, green: 0.92, blue: 0.75, alpha: 1)
let gold = NSColor(calibratedRed: 0.96, green: 0.62, blue: 0.10, alpha: 1)

func drawIcon(in size: CGFloat) {
    let scale = size / 1024.0
    let tile = NSRect(x: 70 * scale, y: 70 * scale, width: 884 * scale, height: 884 * scale)
    let radius = 200 * scale
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: radius, yRadius: radius)
    tilePath.addClip()

    NSGradient(starting: backgroundTop, ending: backgroundBottom)?.draw(in: tilePath, angle: -90)

    // Warm glow behind the glass.
    let glow = NSBezierPath(ovalIn: NSRect(x: 230 * scale, y: 330 * scale, width: 564 * scale, height: 564 * scale))
    gold.withAlphaComponent(0.16).setFill()
    glow.fill()

    // Glass bowl: an open V with curved sides.
    let bowl = NSBezierPath()
    bowl.move(to: NSPoint(x: 312 * scale, y: 742 * scale))
    bowl.curve(
        to: NSPoint(x: 512 * scale, y: 468 * scale),
        controlPoint1: NSPoint(x: 336 * scale, y: 596 * scale),
        controlPoint2: NSPoint(x: 438 * scale, y: 506 * scale)
    )
    bowl.curve(
        to: NSPoint(x: 712 * scale, y: 742 * scale),
        controlPoint1: NSPoint(x: 586 * scale, y: 506 * scale),
        controlPoint2: NSPoint(x: 688 * scale, y: 596 * scale)
    )
    bowl.lineWidth = 34 * scale
    bowl.lineCapStyle = .round
    bowl.lineJoinStyle = .round
    cream.setStroke()
    bowl.stroke()

    // Rim.
    let rim = NSBezierPath()
    rim.move(to: NSPoint(x: 300 * scale, y: 752 * scale))
    rim.line(to: NSPoint(x: 724 * scale, y: 752 * scale))
    rim.lineWidth = 16 * scale
    rim.lineCapStyle = .round
    cream.withAlphaComponent(0.55).setStroke()
    rim.stroke()

    // Wine level.
    let wine = NSBezierPath()
    wine.move(to: NSPoint(x: 366 * scale, y: 642 * scale))
    wine.curve(
        to: NSPoint(x: 658 * scale, y: 642 * scale),
        controlPoint1: NSPoint(x: 452 * scale, y: 614 * scale),
        controlPoint2: NSPoint(x: 572 * scale, y: 614 * scale)
    )
    wine.lineWidth = 22 * scale
    wine.lineCapStyle = .round
    gold.setStroke()
    wine.stroke()

    // Stem and base.
    let stem = NSBezierPath()
    stem.move(to: NSPoint(x: 512 * scale, y: 468 * scale))
    stem.line(to: NSPoint(x: 512 * scale, y: 232 * scale))
    stem.lineWidth = 30 * scale
    stem.lineCapStyle = .round
    cream.setStroke()
    stem.stroke()

    let base = NSBezierPath()
    base.move(to: NSPoint(x: 382 * scale, y: 224 * scale))
    base.line(to: NSPoint(x: 642 * scale, y: 224 * scale))
    base.lineWidth = 34 * scale
    base.lineCapStyle = .round
    cream.setStroke()
    base.stroke()

    // Two little sparkles.
    for (x, y, r) in [(760.0, 820.0, 9.0), (796.0, 760.0, 5.0)] {
        let spark = NSBezierPath(ovalIn: NSRect(x: (x - r) * scale, y: (y - r) * scale, width: 2 * r * scale, height: 2 * r * scale))
        gold.withAlphaComponent(0.85).setFill()
        spark.fill()
    }
}

let outputs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (name, pixels) in outputs {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: pixels, height: pixels)
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.cgContext.setShouldAntialias(true)
    drawIcon(in: CGFloat(pixels))
    NSGraphicsContext.restoreGraphicsState()

    guard let data = rep.representation(using: .png, properties: [:]) else {
        fatalError("could not encode \(name)")
    }
    try data.write(to: iconset.appendingPathComponent(name))
}

print("Wrote \(iconset.path)")
