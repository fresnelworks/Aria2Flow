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

/// Builds a mathematically smooth, zero-wobble S-wave path from two exact tangent circular arcs.
func smoothFlowWave(center: CGPoint, radius r: CGFloat, halfSpanDegrees: CGFloat = 52) -> CGPath {
    let rad = halfSpanDegrees * .pi / 180.0
    // Tangent meeting angle at inflection point = 90° - halfSpan
    // Left arc center sits below-left of inflection; right arc center sits symmetrically above-right.
    let dx = r * cos((90 - halfSpanDegrees) * .pi / 180.0)
    let dy = r * sin((90 - halfSpanDegrees) * .pi / 180.0)

    let leftCenter = CGPoint(x: center.x - dx, y: center.y - dy)
    let rightCenter = CGPoint(x: center.x + dx, y: center.y + dy)

    let leftStart = (.pi / 2) + rad
    let leftEnd = (.pi / 2) - rad
    let rightStart = (3 * .pi / 2) - rad
    let rightEnd = (3 * .pi / 2) + rad

    let path = CGMutablePath()
    // Left crest (clockwise in CG y-up space: from leftStart down to leftEnd)
    path.addArc(center: leftCenter, radius: r, startAngle: leftStart, endAngle: leftEnd, clockwise: true)
    // Right trough (counter-clockwise in CG y-up space: from rightStart to rightEnd)
    path.addArc(center: rightCenter, radius: r, startAngle: rightStart, endAngle: rightEnd, clockwise: false)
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

    // Apple HIG macOS squircle canvas (824x824 inside 1024x1024)
    let margin = w * (100.0 / 1024.0)
    let body = CGRect(x: margin, y: margin, width: w - margin * 2, height: w - margin * 2)
    let squircle = continuousSquircle(in: body)

    // Refined single matte color: deep Swiss cobalt (#155EEF)
    let baseColor = NSColor(srgbRed: 0.082, green: 0.369, blue: 0.937, alpha: 1.0).cgColor

    // 1. Subtle Apple drop shadow + pure single-color squircle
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

    // 2. Centered pure-white geometric Dual-Wave Flow emblem (exact circular-arc tangents)
    let s = body.width
    let cx = body.midX
    let cy = body.midY

    let arcRadius = s * 0.21
    let strokeW = s * 0.086
    let verticalOffset = s * 0.105
    let staggerX = s * 0.028

    cg.saveGState()
    cg.setStrokeColor(NSColor.white.cgColor)
    cg.setLineWidth(strokeW)
    cg.setLineCap(.round)
    cg.setLineJoin(.round)

    // Upper flow stream (shifted slightly left-up for dynamic forward flow)
    let upper = smoothFlowWave(
        center: CGPoint(x: cx - staggerX, y: cy + verticalOffset),
        radius: arcRadius,
        halfSpanDegrees: 44
    )
    cg.addPath(upper)
    cg.strokePath()

    // Lower parallel flow stream (shifted slightly right-down)
    let lower = smoothFlowWave(
        center: CGPoint(x: cx + staggerX, y: cy - verticalOffset),
        radius: arcRadius,
        halfSpanDegrees: 44
    )
    cg.addPath(lower)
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
