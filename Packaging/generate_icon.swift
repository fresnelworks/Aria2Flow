#!/usr/bin/env swift
import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output-dir-for-iconset>\n", stderr)
    exit(1)
}

let iconsetURL = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

/// Apple continuous-curvature macOS squircle path inside `rect`.
func continuousSquircle(in rect: CGRect, cornerFraction: CGFloat = 0.2237) -> CGPath {
    let r = rect.width * cornerFraction
    let path = CGMutablePath()
    let minX = rect.minX, maxX = rect.maxX, minY = rect.minY, maxY = rect.maxY
    let k = r * 1.28195
    let c1 = r * 0.44771

    path.move(to: CGPoint(x: minX + k, y: minY))
    path.addLine(to: CGPoint(x: maxX - k, y: minY))
    path.addCurve(
        to: CGPoint(x: maxX, y: minY + k),
        control1: CGPoint(x: maxX - c1, y: minY),
        control2: CGPoint(x: maxX, y: minY + c1)
    )
    path.addLine(to: CGPoint(x: maxX, y: maxY - k))
    path.addCurve(
        to: CGPoint(x: maxX - k, y: maxY),
        control1: CGPoint(x: maxX, y: maxY - c1),
        control2: CGPoint(x: maxX - c1, y: maxY)
    )
    path.addLine(to: CGPoint(x: minX + k, y: maxY))
    path.addCurve(
        to: CGPoint(x: minX, y: maxY - k),
        control1: CGPoint(x: minX + c1, y: maxY),
        control2: CGPoint(x: minX, y: maxY - c1)
    )
    path.addLine(to: CGPoint(x: minX, y: minY + k))
    path.addCurve(
        to: CGPoint(x: minX + k, y: minY),
        control1: CGPoint(x: minX, y: minY + c1),
        control2: CGPoint(x: minX + c1, y: minY)
    )
    path.closeSubpath()
    return path
}

func renderIcon(size px: Int) -> Data? {
    let w = CGFloat(px)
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
    cg.setShouldAntialias(true)
    cg.setAllowsAntialiasing(true)

    // Exact macOS HIG icon safe canvas: 824x824 squircle inside 1024x1024
    let margin = w * (100.0 / 1024.0)
    let body = CGRect(x: margin, y: margin, width: w - margin * 2, height: w - margin * 2)
    let squircle = continuousSquircle(in: body)

    // Single refined matte color: deep Swiss cobalt (#165DFF)
    let baseColor = NSColor(srgbRed: 0.086, green: 0.365, blue: 1.0, alpha: 1.0).cgColor

    // 1. Subtle macOS drop shadow + solid single-color fill
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -w * (10.0 / 1024.0)),
        blur: w * (22.0 / 1024.0),
        color: NSColor.black.withAlphaComponent(0.26).cgColor
    )
    cg.addPath(squircle)
    cg.setFillColor(baseColor)
    cg.fillPath()
    cg.restoreGState()

    // 2. Simple, iconic centered pure-white geometric downward arrow mark
    let cx = body.midX
    let cy = body.midY
    let s = body.width
    let strokeW = s * 0.095

    cg.saveGState()
    cg.setStrokeColor(NSColor.white.cgColor)
    cg.setLineWidth(strokeW)
    cg.setLineCap(.round)
    cg.setLineJoin(.round)

    // Vertical shaft
    let topY = cy + s * 0.215
    let tipY = cy - s * 0.145
    cg.beginPath()
    cg.move(to: CGPoint(x: cx, y: topY))
    cg.addLine(to: CGPoint(x: cx, y: tipY))
    cg.strokePath()

    // Clean 90-degree chevron head
    let arm = s * 0.175
    cg.beginPath()
    cg.move(to: CGPoint(x: cx - arm, y: tipY + arm))
    cg.addLine(to: CGPoint(x: cx, y: tipY))
    cg.addLine(to: CGPoint(x: cx + arm, y: tipY + arm))
    cg.strokePath()

    // Minimalist horizontal anchor bar underneath
    let barY = cy - s * 0.265
    let barHalf = s * 0.195
    cg.beginPath()
    cg.move(to: CGPoint(x: cx - barHalf, y: barY))
    cg.addLine(to: CGPoint(x: cx + barHalf, y: barY))
    cg.strokePath()
    cg.restoreGState()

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
