#!/usr/bin/env swift
import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

func renderIcon(size: Int) -> CGImage? {
    let s = CGFloat(size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: size * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    let margin = s * 0.06
    let corner = s * 0.22
    let rect = CGRect(x: margin, y: margin, width: s - margin * 2, height: s - margin * 2)
    let path = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)

    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()

    // Soft blue → teal photo-app gradient
    let colors = [
        CGColor(srgbRed: 0.12, green: 0.38, blue: 0.78, alpha: 1),
        CGColor(srgbRed: 0.18, green: 0.55, blue: 0.82, alpha: 1),
        CGColor(srgbRed: 0.20, green: 0.72, blue: 0.70, alpha: 1),
        CGColor(srgbRed: 0.10, green: 0.42, blue: 0.58, alpha: 1),
    ] as CFArray
    if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 0.35, 0.7, 1]) {
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: rect.minX, y: rect.maxY),
            end: CGPoint(x: rect.maxX, y: rect.minY),
            options: []
        )
    }

    // Top sheen
    if let highlight = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.22),
            CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0),
        ] as CFArray,
        locations: [0, 1]
    ) {
        ctx.drawLinearGradient(
            highlight,
            start: CGPoint(x: rect.midX, y: rect.maxY),
            end: CGPoint(x: rect.midX, y: rect.midY),
            options: []
        )
    }

    ctx.restoreGState()

    // Border
    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.28))
    ctx.setLineWidth(max(1.0, s * 0.012))
    ctx.addPath(path)
    ctx.strokePath()

    drawGlyph(in: ctx, size: s, bounds: rect)
    return ctx.makeImage()
}

func drawGlyph(in ctx: CGContext, size s: CGFloat, bounds rect: CGRect) {
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

    let symbolConfig = NSImage.SymbolConfiguration(pointSize: s * 0.42, weight: .medium)
    if let base = NSImage(systemSymbolName: "photo.on.rectangle.angled", accessibilityDescription: nil),
       let image = base.withSymbolConfiguration(symbolConfig) {
        let tinted = NSImage(size: image.size, flipped: false) { r in
            NSColor.white.set()
            r.fill()
            image.draw(in: r, from: .zero, operation: .destinationIn, fraction: 1)
            return true
        }
        let w = min(image.size.width, s * 0.55)
        let h = min(image.size.height, s * 0.55)
        let drawRect = CGRect(
            x: rect.midX - w / 2,
            y: rect.midY - h / 2 + s * 0.01,
            width: w,
            height: h
        )
        tinted.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 0.95)
    } else {
        // Fallback letter
        let text = "IC"
        let font = NSFont.systemFont(ofSize: s * 0.32, weight: .bold)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white,
        ]
        let str = NSAttributedString(string: text, attributes: attrs)
        let sz = str.size()
        str.draw(at: NSPoint(x: rect.midX - sz.width / 2, y: rect.midY - sz.height / 2))
    }

    NSGraphicsContext.restoreGraphicsState()
}

func writePNG(_ image: CGImage, to url: URL) throws {
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw NSError(domain: "Icon", code: 1)
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else {
        throw NSError(domain: "Icon", code: 2)
    }
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let assets = root.appendingPathComponent("Assets", isDirectory: true)
let iconset = assets.appendingPathComponent("AppIcon.iconset", isDirectory: true)
try? FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png"),
]

for (px, name) in sizes {
    guard let img = renderIcon(size: px) else {
        fputs("Failed to render \(px)px\n", stderr)
        exit(1)
    }
    try writePNG(img, to: iconset.appendingPathComponent(name))
}

if let master = renderIcon(size: 1024) {
    try writePNG(master, to: assets.appendingPathComponent("AppIcon-1024.png"))
}

let icns = assets.appendingPathComponent("AppIcon.icns")
let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconset.path, "-o", icns.path]
try process.run()
process.waitUntilExit()
guard process.terminationStatus == 0 else {
    fputs("iconutil failed\n", stderr)
    exit(1)
}

print("Wrote \(icns.path)")
