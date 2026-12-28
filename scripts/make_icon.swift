#!/usr/bin/env swift
import AppKit
import Foundation

// Generates a Material Design 3 inspired NiscalaSCP app icon (.iconset -> .icns)
let rootDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconsetURL = rootDir.appendingPathComponent("Resources/AppIcon.iconset", isDirectory: true)
try? FileManager.default.removeItem(at: iconsetURL)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: s, height: s)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    guard let ctx = NSGraphicsContext.current?.cgContext else { return nil }

    let inset = s * 0.08
    let cardRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = s * 0.22
    let bgPath = CGPath(roundedRect: cardRect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Material Blue gradient background
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()
    let colors = [
        NSColor(srgbRed: 0.10, green: 0.45, blue: 0.91, alpha: 1.0).cgColor, // #1A73E8
        NSColor(srgbRed: 0.05, green: 0.22, blue: 0.56, alpha: 1.0).cgColor  // #0D388F
    ] as CFArray
    if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: cardRect.minX, y: cardRect.maxY),
            end: CGPoint(x: cardRect.maxX, y: cardRect.minY),
            options: []
        )
    }

    // Subtle dark terminal band at bottom
    let termRect = CGRect(x: cardRect.minX, y: cardRect.minY, width: cardRect.width, height: cardRect.height * 0.29)
    ctx.setFillColor(NSColor(srgbRed: 0.07, green: 0.09, blue: 0.13, alpha: 0.92).cgColor)
    ctx.fill(termRect)

    // Dual-pane cards in upper area
    let paneY = cardRect.minY + cardRect.height * 0.36
    let paneH = cardRect.height * 0.49
    let paneW = cardRect.width * 0.37
    let leftPane = CGRect(x: cardRect.minX + cardRect.width * 0.09, y: paneY, width: paneW, height: paneH)
    let rightPane = CGRect(x: cardRect.maxX - cardRect.width * 0.09 - paneW, y: paneY, width: paneW, height: paneH)

    ctx.setFillColor(NSColor(white: 1.0, alpha: 0.16).cgColor)
    ctx.addPath(CGPath(roundedRect: leftPane, cornerWidth: s * 0.04, cornerHeight: s * 0.04, transform: nil))
    ctx.fillPath()
    ctx.addPath(CGPath(roundedRect: rightPane, cornerWidth: s * 0.04, cornerHeight: s * 0.04, transform: nil))
    ctx.fillPath()

    // Bidirectional transfer arrows (crisp white)
    ctx.setStrokeColor(NSColor.white.cgColor)
    ctx.setLineWidth(max(2.0, s * 0.045))
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    let midX = cardRect.midX
    let arrowSpan = cardRect.width * 0.23
    let topArrowY = paneY + paneH * 0.65
    let botArrowY = paneY + paneH * 0.35
    let head = s * 0.065

    // Top arrow (->)
    ctx.move(to: CGPoint(x: midX - arrowSpan, y: topArrowY))
    ctx.addLine(to: CGPoint(x: midX + arrowSpan, y: topArrowY))
    ctx.move(to: CGPoint(x: midX + arrowSpan - head, y: topArrowY + head))
    ctx.addLine(to: CGPoint(x: midX + arrowSpan, y: topArrowY))
    ctx.addLine(to: CGPoint(x: midX + arrowSpan - head, y: topArrowY - head))
    ctx.strokePath()

    // Bottom arrow (<-)
    ctx.setStrokeColor(NSColor(srgbRed: 0.64, green: 0.85, blue: 1.0, alpha: 1.0).cgColor)
    ctx.move(to: CGPoint(x: midX + arrowSpan, y: botArrowY))
    ctx.addLine(to: CGPoint(x: midX - arrowSpan, y: botArrowY))
    ctx.move(to: CGPoint(x: midX - arrowSpan + head, y: botArrowY + head))
    ctx.addLine(to: CGPoint(x: midX - arrowSpan, y: botArrowY))
    ctx.addLine(to: CGPoint(x: midX - arrowSpan + head, y: botArrowY - head))
    ctx.strokePath()

    // Terminal prompt chevron ">_" in dark bottom band
    ctx.setStrokeColor(NSColor(srgbRed: 0.46, green: 0.87, blue: 0.55, alpha: 1.0).cgColor)
    ctx.setLineWidth(max(1.5, s * 0.032))
    let pX = cardRect.minX + cardRect.width * 0.16
    let pY = cardRect.minY + cardRect.height * 0.145
    let ch = s * 0.045
    ctx.move(to: CGPoint(x: pX, y: pY + ch))
    ctx.addLine(to: CGPoint(x: pX + ch, y: pY))
    ctx.addLine(to: CGPoint(x: pX, y: pY - ch))
    ctx.strokePath()

    ctx.move(to: CGPoint(x: pX + ch * 1.8, y: pY - ch))
    ctx.addLine(to: CGPoint(x: pX + ch * 3.4, y: pY - ch))
    ctx.strokePath()

    ctx.restoreGState()
    NSGraphicsContext.restoreGraphicsState()

    return rep.representation(using: .png, properties: [:])
}

let entries: [(String, Int)] = [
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

for (filename, px) in entries {
    if let png = renderIcon(size: px) {
        try png.write(to: iconsetURL.appendingPathComponent(filename))
    }
}

print("Generated iconset at \(iconsetURL.path)")
