import Foundation
import AppKit
import CoreGraphics

let currentDir = FileManager.default.currentDirectoryPath
let outPath = "\(currentDir)/assets/hero_banner.png"
let iconPath = "\(currentDir)/scripts/dmg_assets/app_icon.png"

let size = NSSize(width: 850, height: 340)
let scale: CGFloat = 2.0

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(size.width * scale),
    pixelsHigh: Int(size.height * scale),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .calibratedRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!
rep.size = size

NSGraphicsContext.saveGraphicsState()
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = ctx
let cgCtx = ctx.cgContext

// Rounded card clip matching ReTypeR hero_banner
let bgRect = NSRect(origin: .zero, size: size)
let clip = NSBezierPath(roundedRect: bgRect, xRadius: 18, yRadius: 18)
clip.addClip()

// Dark carbon SingAR/ReTypeR background gradient
let bgGrad = NSGradient(
    starting: NSColor(calibratedRed: 0.08, green: 0.085, blue: 0.105, alpha: 1.0),
    ending: NSColor(calibratedRed: 0.11, green: 0.125, blue: 0.145, alpha: 1.0)
)
bgGrad?.draw(in: bgRect, angle: -25)

// Subtle border hairline
let strokePath = NSBezierPath(roundedRect: bgRect.insetBy(dx: 0.75, dy: 0.75), xRadius: 17.5, yRadius: 17.5)
NSColor.white.withAlphaComponent(0.08).setStroke()
strokePath.lineWidth = 1.5
strokePath.stroke()

// Soft green circular halo behind M-tovik logo on the left
let logoCenter = NSPoint(x: 168, y: size.height / 2)
let haloRadius: CGFloat = 104
let haloRect = NSRect(
    x: logoCenter.x - haloRadius,
    y: logoCenter.y - haloRadius,
    width: haloRadius * 2,
    height: haloRadius * 2
)
NSColor(calibratedRed: 0.14, green: 0.76, blue: 0.44, alpha: 0.14).setFill()
NSBezierPath(ovalIn: haloRect).fill()

if let appIcon = NSImage(contentsOfFile: iconPath) {
    let iconSize: CGFloat = 152
    let iconRect = NSRect(
        x: logoCenter.x - iconSize / 2,
        y: logoCenter.y - iconSize / 2,
        width: iconSize,
        height: iconSize
    )
    appIcon.draw(in: iconRect)
}

// Right side text block matching ReTypeR proportions
let textX: CGFloat = 310
let titleAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 44, weight: .bold),
    .foregroundColor: NSColor.white
]
"M-tovik".draw(at: NSPoint(x: textX, y: 235), withAttributes: titleAttrs)

let subAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 16.5, weight: .regular),
    .foregroundColor: NSColor.white.withAlphaComponent(0.78)
]
"Silent Trackpad Virtual Keyboard & Split-Zone Mouse for macOS".draw(
    at: NSPoint(x: textX, y: 198),
    withAttributes: subAttrs
)

// Feature demonstration capsule matching ReTypeR's `ghbdtn -> привет` capsule
let pillRect = NSRect(x: textX, y: 120, width: 472, height: 54)
let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: 12, yRadius: 12)
NSColor.white.withAlphaComponent(0.055).setFill()
pillPath.fill()
NSColor.white.withAlphaComponent(0.14).setStroke()
pillPath.lineWidth = 1.0
pillPath.stroke()

let monoLeftAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.monospacedSystemFont(ofSize: 15, weight: .semibold),
    .foregroundColor: NSColor(calibratedRed: 0.25, green: 0.88, blue: 0.54, alpha: 1.0)
]
let monoArrowAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 15, weight: .bold),
    .foregroundColor: NSColor.white.withAlphaComponent(0.45)
]
let monoRightAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.monospacedSystemFont(ofSize: 15, weight: .semibold),
    .foregroundColor: NSColor.white.withAlphaComponent(0.95)
]

"Corner Arc".draw(at: NSPoint(x: textX + 20, y: 138), withAttributes: monoLeftAttrs)
"→".draw(at: NSPoint(x: textX + 124, y: 138), withAttributes: monoArrowAttrs)
"1:1 Glass HUD".draw(at: NSPoint(x: textX + 150, y: 138), withAttributes: monoRightAttrs)

// Right keycap badge inside pill ("0 dB • EN/RU")
let keyRect = NSRect(x: pillRect.maxX - 134, y: pillRect.minY + 10, width: 120, height: 34)
let keyPath = NSBezierPath(roundedRect: keyRect, xRadius: 8, yRadius: 8)
NSColor.white.withAlphaComponent(0.08).setFill()
keyPath.fill()
NSColor.white.withAlphaComponent(0.18).setStroke()
keyPath.lineWidth = 1.0
keyPath.stroke()

let keyLabel = "QWERTY / ЙЦУКЕН"
let keyAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 10.5, weight: .semibold),
    .foregroundColor: NSColor.white.withAlphaComponent(0.90)
]
let keySize = keyLabel.size(withAttributes: keyAttrs)
keyLabel.draw(
    at: NSPoint(x: keyRect.midX - keySize.width / 2, y: keyRect.midY - keySize.height / 2 + 1),
    withAttributes: keyAttrs
)

// Bottom highlight strip
let bottomAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 13.5, weight: .medium),
    .foregroundColor: NSColor(calibratedRed: 0.90, green: 0.72, blue: 0.34, alpha: 0.92)
]
"⚡ 120 Hz Multitouch  •  🔒 100% Private Offline  •  🍏 Native Swift & AppKit".draw(
    at: NSPoint(x: textX, y: 74),
    withAttributes: bottomAttrs
)

NSGraphicsContext.restoreGraphicsState()

guard let pngData = rep.representation(using: .png, properties: [:]) else {
    fatalError("Failed to encode hero_banner.png")
}
try FileManager.default.createDirectory(atPath: "\(currentDir)/assets", withIntermediateDirectories: true)
try pngData.write(to: URL(fileURLWithPath: outPath))
print("Saved hero banner to \(outPath)")
