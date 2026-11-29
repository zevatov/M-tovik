import Foundation
import AppKit
import CoreGraphics

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconSetURL = root.appendingPathComponent("Sources/App/Assets.xcassets/AppIcon.appiconset", isDirectory: true)
try FileManager.default.createDirectory(at: iconSetURL, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> Data? {
    let size = NSSize(width: pixelSize, height: pixelSize)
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
    rep.size = size

    NSGraphicsContext.saveGraphicsState()
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = ctx
    let cgCtx = ctx.cgContext
    let s = CGFloat(pixelSize)

    // macOS icon grid squircle (824x824 inside 1024x1024 proportions)
    let inset = s * (100.0 / 1024.0)
    let iconRect = NSRect(x: inset, y: inset, width: s - inset * 2.0, height: s - inset * 2.0)
    let radius = s * (185.0 / 1024.0)

    cgCtx.saveGState()
    cgCtx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.02),
        blur: s * 0.032,
        color: NSColor.black.withAlphaComponent(0.36).cgColor
    )
    let shadowPath = NSBezierPath(roundedRect: iconRect, xRadius: radius, yRadius: radius)
    NSColor(calibratedRed: 1.0, green: 0.48, blue: 0.08, alpha: 1.0).setFill()
    shadowPath.fill()
    cgCtx.restoreGState()

    let squirclePath = NSBezierPath(roundedRect: iconRect, xRadius: radius, yRadius: radius)
    squirclePath.addClip()

    let orangeStart = NSColor(calibratedRed: 1.0, green: 0.42, blue: 0.05, alpha: 1.0)
    let orangeMid = NSColor(calibratedRed: 1.0, green: 0.54, blue: 0.10, alpha: 1.0)
    let orangeEnd = NSColor(calibratedRed: 1.0, green: 0.66, blue: 0.16, alpha: 1.0)
    let gradient = NSGradient(colorsAndLocations: (orangeStart, 0.0), (orangeMid, 0.55), (orangeEnd, 1.0))
    gradient?.draw(in: iconRect, angle: -45)

    // Subtle green-tinted ambient rim at bottom-right + white top sheen
    let rimPath = NSBezierPath(roundedRect: iconRect.insetBy(dx: 1, dy: 1), xRadius: max(2, radius - 1), yRadius: max(2, radius - 1))
    NSColor.white.withAlphaComponent(0.24).setStroke()
    rimPath.lineWidth = max(1, s * 0.003)
    rimPath.stroke()

    // Draw the "hand.draw" SF Symbol cleanly centered in white
    let symSize = s * 0.42
    let symConfig = NSImage.SymbolConfiguration(pointSize: symSize, weight: .semibold)
        .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
    if let glyph = NSImage(systemSymbolName: "hand.draw", accessibilityDescription: "M-tovik")?
        .withSymbolConfiguration(symConfig) {
        let gSize = glyph.size
        let drawW = min(iconRect.width * 0.64, gSize.width)
        let scale = gSize.width > 0 ? (drawW / gSize.width) : 1.0
        let drawH = gSize.height * scale
        let drawRect = NSRect(
            x: (s - drawW) / 2.0,
            y: (s - drawH) / 2.0,
            width: drawW,
            height: drawH
        )
        cgCtx.saveGState()
        cgCtx.setShadow(
            offset: CGSize(width: 0, height: -s * 0.012),
            blur: s * 0.025,
            color: NSColor.black.withAlphaComponent(0.22).cgColor
        )
        glyph.draw(in: drawRect)
        cgCtx.restoreGState()
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

struct IconSpec {
    let filename: String
    let size: String
    let scale: String
    let pixels: Int
}

let specs: [IconSpec] = [
    IconSpec(filename: "icon_16x16.png", size: "16x16", scale: "1x", pixels: 16),
    IconSpec(filename: "icon_16x16@2x.png", size: "16x16", scale: "2x", pixels: 32),
    IconSpec(filename: "icon_32x32.png", size: "32x32", scale: "1x", pixels: 32),
    IconSpec(filename: "icon_32x32@2x.png", size: "32x32", scale: "2x", pixels: 64),
    IconSpec(filename: "icon_128x128.png", size: "128x128", scale: "1x", pixels: 128),
    IconSpec(filename: "icon_128x128@2x.png", size: "128x128", scale: "2x", pixels: 256),
    IconSpec(filename: "icon_256x256.png", size: "256x256", scale: "1x", pixels: 256),
    IconSpec(filename: "icon_256x256@2x.png", size: "256x256", scale: "2x", pixels: 512),
    IconSpec(filename: "icon_512x512.png", size: "512x512", scale: "1x", pixels: 512),
    IconSpec(filename: "icon_512x512@2x.png", size: "512x512", scale: "2x", pixels: 1024)
]

var imagesArray: [[String: String]] = []
for spec in specs {
    if let data = renderIcon(pixelSize: spec.pixels) {
        try data.write(to: iconSetURL.appendingPathComponent(spec.filename))
        imagesArray.append([
            "filename": spec.filename,
            "idiom": "mac",
            "scale": spec.scale,
            "size": spec.size
        ])
    }
}

let contents: [String: Any] = [
    "images": imagesArray,
    "info": ["author": "xcode", "version": 1]
]
let jsonData = try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
try jsonData.write(to: iconSetURL.appendingPathComponent("Contents.json"))
print("Generated AppIcon.appiconset with \(imagesArray.count) PNG sizes.")
