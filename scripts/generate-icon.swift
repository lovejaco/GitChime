#!/usr/bin/env swift

import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-icon.swift <output-icns-path>\n", stderr)
    exit(1)
}

let outputICNSPath = CommandLine.arguments[1]
let outputURL = URL(fileURLWithPath: outputICNSPath)
let tempDir = FileManager.default.temporaryDirectory
    .appendingPathComponent("GitChimeIcon-\(UUID().uuidString)", isDirectory: true)
let iconsetURL = tempDir.appendingPathComponent("AppIcon.iconset", isDirectory: true)

try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)
defer {
    try? FileManager.default.removeItem(at: tempDir)
}

struct IconSizeSpec {
    let filename: String
    let pixelSize: Int
}

let specs: [IconSizeSpec] = [
    IconSizeSpec(filename: "icon_16x16.png", pixelSize: 16),
    IconSizeSpec(filename: "icon_16x16@2x.png", pixelSize: 32),
    IconSizeSpec(filename: "icon_32x32.png", pixelSize: 32),
    IconSizeSpec(filename: "icon_32x32@2x.png", pixelSize: 64),
    IconSizeSpec(filename: "icon_128x128.png", pixelSize: 128),
    IconSizeSpec(filename: "icon_128x128@2x.png", pixelSize: 256),
    IconSizeSpec(filename: "icon_256x256.png", pixelSize: 256),
    IconSizeSpec(filename: "icon_256x256@2x.png", pixelSize: 512),
    IconSizeSpec(filename: "icon_512x512.png", pixelSize: 512),
    IconSizeSpec(filename: "icon_512x512@2x.png", pixelSize: 1024)
]

func renderIconPNG(pixelSize: Int) -> Data? {
    let size = CGFloat(pixelSize)
    guard let bitmap = NSBitmapImageRep(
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
    ) else {
        return nil
    }
    bitmap.size = NSSize(width: size, height: size)

    NSGraphicsContext.saveGraphicsState()
    guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
        NSGraphicsContext.restoreGraphicsState()
        return nil
    }
    NSGraphicsContext.current = context

    let canvas = NSRect(x: 0, y: 0, width: size, height: size)
    let inset = size * 0.08
    let iconRect = canvas.insetBy(dx: inset, dy: inset)
    let cornerRadius = iconRect.width * 0.225

    // macOS rounded-square background with slate-to-indigo gradient
    let squirclePath = NSBezierPath(roundedRect: iconRect, xRadius: cornerRadius, yRadius: cornerRadius)
    squirclePath.addClip()

    let gradient = NSGradient(
        colors: [
            NSColor(calibratedRed: 0.11, green: 0.14, blue: 0.24, alpha: 1.0),
            NSColor(calibratedRed: 0.24, green: 0.27, blue: 0.56, alpha: 1.0),
            NSColor(calibratedRed: 0.34, green: 0.33, blue: 0.72, alpha: 1.0)
        ]
    )
    gradient?.draw(in: iconRect, angle: -55)

    // Subtle top highlight border
    let borderPath = NSBezierPath(roundedRect: iconRect.insetBy(dx: max(0.5, size * 0.008), dy: max(0.5, size * 0.008)), xRadius: cornerRadius, yRadius: cornerRadius)
    borderPath.lineWidth = max(1, size * 0.015)
    NSColor.white.withAlphaComponent(0.18).setStroke()
    borderPath.stroke()

    // Crisp white bell chime SF Symbol
    let symbolConfig = NSImage.SymbolConfiguration(pointSize: size * 0.44, weight: .semibold)
    if let bellImage = NSImage(systemSymbolName: "bell.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(symbolConfig) {
        let tinted = NSImage(size: bellImage.size)
        tinted.lockFocus()
        NSColor.white.set()
        let imgRect = NSRect(origin: .zero, size: bellImage.size)
        bellImage.draw(in: imgRect)
        imgRect.fill(using: .sourceAtop)
        tinted.unlockFocus()

        let drawRect = NSRect(
            x: (size - bellImage.size.width) / 2,
            y: (size - bellImage.size.height) / 2 - size * 0.01,
            width: bellImage.size.width,
            height: bellImage.size.height
        )
        tinted.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
    }

    // Accent notification chime dot
    let dotSize = size * 0.14
    let dotRect = NSRect(
        x: size * 0.58,
        y: size * 0.58,
        width: dotSize,
        height: dotSize
    )
    NSColor(calibratedRed: 0.30, green: 0.85, blue: 0.70, alpha: 1.0).setFill()
    NSBezierPath(ovalIn: dotRect).fill()

    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])
}

for spec in specs {
    guard let pngData = renderIconPNG(pixelSize: spec.pixelSize) else {
        fputs("Failed to render \(spec.filename)\n", stderr)
        exit(1)
    }
    try pngData.write(to: iconsetURL.appendingPathComponent(spec.filename))
}

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconsetURL.path, "-o", outputURL.path]
try process.run()
process.waitUntilExit()

if process.terminationStatus != 0 {
    fputs("iconutil failed with status \(process.terminationStatus)\n", stderr)
    exit(process.terminationStatus)
}
