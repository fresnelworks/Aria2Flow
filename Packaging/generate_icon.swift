#!/usr/bin/env swift
import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output-dir-for-iconset>\n", stderr)
    exit(1)
}

let iconsetURL = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

func renderIcon(size px: Int) -> Data? {
    let size = CGSize(width: px, height: px)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext

    let inset = size.width * 0.08
    let rect = CGRect(x: inset, y: inset, width: size.width - inset * 2, height: size.height - inset * 2)
    let radius = rect.width * 0.225
    let squircle = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

    cg.saveGState()
    squircle.addClip()

    // Deep sky-to-ocean macOS gradient
    let colors = [
        NSColor(calibratedRed: 0.06, green: 0.56, blue: 0.98, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.07, green: 0.30, blue: 0.85, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.14, green: 0.16, blue: 0.54, alpha: 1.0).cgColor,
    ] as CFArray
    let space = CGColorSpaceCreateDeviceRGB()
    if let grad = CGGradient(colorsSpace: space, colors: colors, locations: [0.0, 0.55, 1.0]) {
        cg.drawLinearGradient(
            grad,
            start: CGPoint(x: rect.minX, y: rect.maxY),
            end: CGPoint(x: rect.maxX, y: rect.minY),
            options: []
        )
    }

    // Subtle flowing wave ribbon in lower third
    let wave = NSBezierPath()
    wave.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.30))
    wave.curve(
        to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.36),
        controlPoint1: CGPoint(x: rect.minX + rect.width * 0.35, y: rect.minY + rect.height * 0.46),
        controlPoint2: CGPoint(x: rect.minX + rect.width * 0.65, y: rect.minY + rect.height * 0.16)
    )
    wave.line(to: CGPoint(x: rect.maxX, y: rect.minY))
    wave.line(to: CGPoint(x: rect.minX, y: rect.minY))
    wave.close()
    NSColor.white.withAlphaComponent(0.14).setFill()
    wave.fill()

    // Crisp downward flow arrow
    let cx = rect.midX
    let strokeW = rect.width * 0.088
    cg.setLineCap(.round)
    cg.setLineJoin(.round)
    cg.setLineWidth(strokeW)
    cg.setStrokeColor(NSColor.white.cgColor)

    // Vertical shaft
    cg.beginPath()
    cg.move(to: CGPoint(x: cx, y: rect.minY + rect.height * 0.74))
    cg.addLine(to: CGPoint(x: cx, y: rect.minY + rect.height * 0.36))
    cg.strokePath()

    // Chevron head
    let wing = rect.width * 0.19
    cg.beginPath()
    cg.move(to: CGPoint(x: cx - wing, y: rect.minY + rect.height * 0.49))
    cg.addLine(to: CGPoint(x: cx, y: rect.minY + rect.height * 0.31))
    cg.addLine(to: CGPoint(x: cx + wing, y: rect.minY + rect.height * 0.49))
    cg.strokePath()

    // Base tray line
    let trayHalf = rect.width * 0.24
    cg.beginPath()
    cg.move(to: CGPoint(x: cx - trayHalf, y: rect.minY + rect.height * 0.21))
    cg.addLine(to: CGPoint(x: cx + trayHalf, y: rect.minY + rect.height * 0.21))
    cg.strokePath()

    cg.restoreGState()

    // Subtle glass border highlight
    NSColor.white.withAlphaComponent(0.22).setStroke()
    squircle.lineWidth = max(1.0, size.width * 0.008)
    squircle.stroke()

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
    ("icon_512x512@2x.png", 1024),
]

for (name, px) in specs {
    if let data = renderIcon(size: px) {
        try data.write(to: iconsetURL.appendingPathComponent(name))
    }
}
