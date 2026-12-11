import AppKit
import Foundation

let args = CommandLine.arguments
let outDir = args.count > 1 ? args[1] : "."
let iconsetURL = URL(fileURLWithPath: outDir).appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconsetURL)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> Data? {
    let s = CGFloat(pixelSize)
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
    rep.size = NSSize(width: s, height: s)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    guard let ctx = NSGraphicsContext.current?.cgContext else { return nil }

    // Squircle-like macOS rounded background
    let inset = s * 0.08
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let corner = rect.width * 0.225
    let bgPath = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.02), blur: s * 0.04, color: NSColor.black.withAlphaComponent(0.28).cgColor)
    ctx.addPath(bgPath)
    ctx.setFillColor(NSColor(calibratedRed: 0.11, green: 0.24, blue: 0.48, alpha: 1.0).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Gradient fill inside squircle
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()
    let colors = [
        NSColor(calibratedRed: 0.13, green: 0.42, blue: 0.85, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.08, green: 0.20, blue: 0.44, alpha: 1.0).cgColor
    ] as CFArray
    if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: s), end: CGPoint(x: s, y: 0), options: [])
    }
    ctx.restoreGState()

    // White document sheet inside
    let docW = rect.width * 0.62
    let docH = rect.height * 0.68
    let docX = (s - docW) / 2
    let docY = (s - docH) / 2
    let docRect = CGRect(x: docX, y: docY, width: docW, height: docH)
    let docPath = CGPath(roundedRect: docRect, cornerWidth: s * 0.055, cornerHeight: s * 0.055, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.03, color: NSColor.black.withAlphaComponent(0.22).cgColor)
    ctx.addPath(docPath)
    ctx.setFillColor(NSColor.white.withAlphaComponent(0.97).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Header accent bar & stylized text lines inside sheet
    let padX = docW * 0.15
    let lineH = max(2, s * 0.036)
    let lineY1 = docY + docH * 0.72
    let lineY2 = docY + docH * 0.56
    let lineY3 = docY + docH * 0.42
    let lineY4 = docY + docH * 0.28

    // Top blue accent bar (heading)
    ctx.setFillColor(NSColor(calibratedRed: 0.09, green: 0.44, blue: 0.90, alpha: 1.0).cgColor)
    ctx.fill(CGRect(x: docX + padX, y: lineY1, width: docW * 0.48, height: lineH * 1.35))

    // Body text lines
    ctx.setFillColor(NSColor(calibratedWhite: 0.26, alpha: 0.85).cgColor)
    ctx.fill(CGRect(x: docX + padX, y: lineY2, width: docW * 0.70, height: lineH))
    ctx.fill(CGRect(x: docX + padX, y: lineY3, width: docW * 0.60, height: lineH))
    ctx.fill(CGRect(x: docX + padX, y: lineY4, width: docW * 0.42, height: lineH))

    // Orange lightning / speed pill badge on bottom-right corner
    let badgeW = s * 0.30
    let badgeH = s * 0.17
    let badgeRect = CGRect(x: docX + docW - badgeW * 0.78, y: docY - badgeH * 0.12, width: badgeW, height: badgeH)
    let badgePath = CGPath(roundedRect: badgeRect, cornerWidth: badgeH * 0.45, cornerHeight: badgeH * 0.45, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.01), blur: s * 0.02, color: NSColor.black.withAlphaComponent(0.25).cgColor)
    ctx.addPath(badgePath)
    ctx.setFillColor(NSColor(calibratedRed: 0.96, green: 0.52, blue: 0.12, alpha: 1.0).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Draw "MD" / "--" mark inside badge
    let label = "N--" as NSString
    let font = NSFont.monospacedSystemFont(ofSize: badgeH * 0.62, weight: .heavy)
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: NSColor.white
    ]
    let textSize = label.size(withAttributes: attrs)
    let textOrigin = CGPoint(
        x: badgeRect.midX - textSize.width / 2,
        y: badgeRect.midY - textSize.height / 2
    )
    label.draw(at: textOrigin, withAttributes: attrs)

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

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
    (1024, "icon_512x512@2x.png")
]

for (px, name) in sizes {
    if let data = renderIcon(pixelSize: px) {
        try data.write(to: iconsetURL.appendingPathComponent(name))
    }
}
print("Generated iconset at \(iconsetURL.path)")
