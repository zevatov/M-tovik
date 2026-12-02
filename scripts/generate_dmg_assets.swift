import Foundation
import AppKit
import CoreGraphics

let currentDir = FileManager.default.currentDirectoryPath
let bgPath = "\(currentDir)/dmg_background.png"
let previewMockupPath = "\(currentDir)/assets/real_dmg_window.png"
let githubIconPath = "\(currentDir)/scripts/dmg_assets/github_white.png"
let telegramIconPath = "\(currentDir)/scripts/dmg_assets/telegram_white.png"
let appIconPath = "\(currentDir)/scripts/dmg_assets/app_icon.png"

let bgSize = NSSize(width: 660, height: 480)
let scale: CGFloat = 2.0 // Retina 2x (1320x960)

func createRetinaBitmap(size: NSSize) -> NSBitmapImageRep {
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
    return rep
}

// ----------------------------------------------------
// 1. GENERATE BACKGROUND IMAGE (dmg_background.png)
// ----------------------------------------------------
let bgRep = createRetinaBitmap(size: bgSize)
NSGraphicsContext.saveGraphicsState()
let bgContext = NSGraphicsContext(bitmapImageRep: bgRep)!
NSGraphicsContext.current = bgContext

// M-tovik emerald green brand gradient (-45 degrees, matching ReTypeR layout)
let brandStart = NSColor(calibratedRed: 14/255, green: 148/255, blue: 76/255, alpha: 1.0)
let brandEnd = NSColor(calibratedRed: 34/255, green: 211/255, blue: 110/255, alpha: 1.0)
let gradient = NSGradient(starting: brandStart, ending: brandEnd)
gradient?.draw(in: NSRect(origin: .zero, size: bgSize), angle: -45)

// Subtle decorative crosses & trackpad/keyboard glyphs
let infoColor = NSColor.white.withAlphaComponent(0.10)
let infoAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 18, weight: .bold),
    .foregroundColor: infoColor
]

func drawCross(at point: NSPoint) {
    let crossPath = NSBezierPath()
    crossPath.move(to: NSPoint(x: point.x - 5, y: point.y))
    crossPath.line(to: NSPoint(x: point.x + 5, y: point.y))
    crossPath.move(to: NSPoint(x: point.x, y: point.y - 5))
    crossPath.line(to: NSPoint(x: point.x, y: point.y + 5))
    crossPath.lineWidth = 1.5
    NSColor.white.withAlphaComponent(0.14).setStroke()
    crossPath.stroke()
}

drawCross(at: NSPoint(x: 30, y: 30))
drawCross(at: NSPoint(x: bgSize.width - 30, y: 30))
drawCross(at: NSPoint(x: 30, y: bgSize.height - 30))
drawCross(at: NSPoint(x: bgSize.width - 30, y: bgSize.height - 30))

"Q".draw(at: NSPoint(x: 68, y: 405), withAttributes: infoAttrs)
"Й".draw(at: NSPoint(x: bgSize.width - 96, y: 405), withAttributes: infoAttrs)

let letterAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 13, weight: .medium),
    .foregroundColor: infoColor
]
"EN".draw(at: NSPoint(x: 56, y: 360), withAttributes: letterAttrs)
"RU".draw(at: NSPoint(x: bgSize.width - 80, y: 360), withAttributes: letterAttrs)
"0 dB".draw(at: NSPoint(x: bgSize.width / 2 - 14, y: 67), withAttributes: letterAttrs)

// Translucent card for drag-and-drop
let panelRect = NSRect(x: 50, y: 135, width: 560, height: 210)
let panelPath = NSBezierPath(roundedRect: panelRect, xRadius: 18, yRadius: 18)
NSColor.white.withAlphaComponent(0.10).set()
panelPath.fill()
NSColor.white.withAlphaComponent(0.20).set()
panelPath.lineWidth = 1.5
panelPath.stroke()

// Solid chevron arrow (centered at X=330, Y=240)
let arrowPath = NSBezierPath()
let arrowY: CGFloat = 240
let arrowH: CGFloat = 16
let arrowTipW: CGFloat = 24
let arrowBodyW: CGFloat = 36
let arrowStart: CGFloat = 330 - (arrowBodyW + arrowTipW) / 2

arrowPath.move(to: NSPoint(x: arrowStart, y: arrowY - arrowH / 2))
arrowPath.line(to: NSPoint(x: arrowStart + arrowBodyW, y: arrowY - arrowH / 2))
arrowPath.line(to: NSPoint(x: arrowStart + arrowBodyW, y: arrowY - arrowH))
arrowPath.line(to: NSPoint(x: arrowStart + arrowBodyW + arrowTipW, y: arrowY))
arrowPath.line(to: NSPoint(x: arrowStart + arrowBodyW, y: arrowY + arrowH))
arrowPath.line(to: NSPoint(x: arrowStart + arrowBodyW, y: arrowY + arrowH / 2))
arrowPath.line(to: NSPoint(x: arrowStart, y: arrowY + arrowH / 2))
arrowPath.close()

NSColor.white.withAlphaComponent(0.45).set()
arrowPath.fill()

// Header: Title "M-tovik" & Subtitle
let titleText = "M-tovik"
let titleFont = NSFont.systemFont(ofSize: 34, weight: .bold)
let titleAttrs: [NSAttributedString.Key: Any] = [
    .font: titleFont,
    .foregroundColor: NSColor.white
]
let titleSize = titleText.size(withAttributes: titleAttrs)
titleText.draw(at: NSPoint(x: (bgSize.width - titleSize.width) / 2, y: bgSize.height - 62), withAttributes: titleAttrs)

let subtitleText = "Перетащите M-tovik в Applications для установки"
let subtitleFont = NSFont.systemFont(ofSize: 13, weight: .medium)
let subtitleAttrs: [NSAttributedString.Key: Any] = [
    .font: subtitleFont,
    .foregroundColor: NSColor.white.withAlphaComponent(0.88)
]
let subtitleSize = subtitleText.size(withAttributes: subtitleAttrs)
subtitleText.draw(at: NSPoint(x: (bgSize.width - subtitleSize.width) / 2, y: bgSize.height - 88), withAttributes: subtitleAttrs)

// Bottom links: GitHub & Telegram
let linkFont = NSFont.systemFont(ofSize: 12, weight: .medium)
let linkAttrs: [NSAttributedString.Key: Any] = [
    .font: linkFont,
    .foregroundColor: NSColor.white.withAlphaComponent(0.92)
]
let logoSize = NSSize(width: 18, height: 18)
let bottomY: CGFloat = 68

if let ghIcon = NSImage(contentsOfFile: githubIconPath) {
    ghIcon.draw(in: NSRect(x: 50, y: bottomY - 1, width: logoSize.width, height: logoSize.height), from: .zero, operation: .sourceOver, fraction: 0.92)
}
let githubText = "github.com/zevatov/M-tovik"
githubText.draw(at: NSPoint(x: 74, y: bottomY), withAttributes: linkAttrs)

let telegramText = "t.me/vostr_dev"
let tgTextSize = telegramText.size(withAttributes: linkAttrs)
let tgRightPadding: CGFloat = 50
let tgTextX = bgSize.width - tgTextSize.width - tgRightPadding
let tgLogoX = tgTextX - 24

if let tgIcon = NSImage(contentsOfFile: telegramIconPath) {
    tgIcon.draw(in: NSRect(x: tgLogoX, y: bottomY - 1, width: logoSize.width, height: logoSize.height), from: .zero, operation: .sourceOver, fraction: 0.92)
}
telegramText.draw(at: NSPoint(x: tgTextX, y: bottomY), withAttributes: linkAttrs)

NSGraphicsContext.restoreGraphicsState()

guard let bgPngData = bgRep.representation(using: .png, properties: [:]) else {
    fatalError("Failed to encode background PNG")
}
try bgPngData.write(to: URL(fileURLWithPath: bgPath))
print("Saved background image to \(bgPath)")

// ----------------------------------------------------
// 2. GENERATE MOCKUP OF OPENED DMG WINDOW (assets/real_dmg_window.png)
// ----------------------------------------------------
let titleBarHeight: CGFloat = 38
let windowSize = NSSize(width: bgSize.width, height: bgSize.height + titleBarHeight)
let mockupRep = createRetinaBitmap(size: windowSize)

NSGraphicsContext.saveGraphicsState()
let mockupContext = NSGraphicsContext(bitmapImageRep: mockupRep)!
NSGraphicsContext.current = mockupContext

let windowRect = NSRect(origin: .zero, size: windowSize)
let windowClip = NSBezierPath(roundedRect: windowRect, xRadius: 12, yRadius: 12)
windowClip.addClip()

let bgImg = NSImage(data: bgPngData)!
bgImg.draw(in: NSRect(x: 0, y: 0, width: bgSize.width, height: bgSize.height))

let titleBarRect = NSRect(x: 0, y: bgSize.height, width: bgSize.width, height: titleBarHeight)
NSColor(red: 0.15, green: 0.15, blue: 0.16, alpha: 1.0).set()
titleBarRect.fill()

let trafficY = bgSize.height + (titleBarHeight - 12) / 2
NSColor(red: 1.0, green: 0.36, blue: 0.34, alpha: 1.0).set()
NSBezierPath(ovalIn: NSRect(x: 14, y: trafficY, width: 12, height: 12)).fill()
NSColor(red: 1.0, green: 0.74, blue: 0.18, alpha: 1.0).set()
NSBezierPath(ovalIn: NSRect(x: 34, y: trafficY, width: 12, height: 12)).fill()
NSColor(red: 0.16, green: 0.79, blue: 0.29, alpha: 1.0).set()
NSBezierPath(ovalIn: NSRect(x: 54, y: trafficY, width: 12, height: 12)).fill()

let winTitle = "M-tovik"
let winTitleAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 13, weight: .medium),
    .foregroundColor: NSColor.white.withAlphaComponent(0.85)
]
let winTitleSize = winTitle.size(withAttributes: winTitleAttrs)
winTitle.draw(
    at: NSPoint(x: (bgSize.width - winTitleSize.width) / 2, y: bgSize.height + (titleBarHeight - winTitleSize.height) / 2),
    withAttributes: winTitleAttrs
)

let iconPixelSize: CGFloat = 110
let labelAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 12, weight: .medium),
    .foregroundColor: NSColor.white
]

if let appIcon = NSImage(contentsOfFile: appIconPath) {
    let appRect = NSRect(x: 180 - iconPixelSize / 2, y: 240 - iconPixelSize / 2 + 10, width: iconPixelSize, height: iconPixelSize)
    appIcon.draw(in: appRect, from: .zero, operation: .sourceOver, fraction: 1.0)

    let label = "M-tovik"
    let lSize = label.size(withAttributes: labelAttrs)
    let labelRect = NSRect(x: 180 - lSize.width / 2 - 6, y: 240 - iconPixelSize / 2 - 12, width: lSize.width + 12, height: lSize.height + 2)
    NSColor.black.withAlphaComponent(0.4).set()
    NSBezierPath(roundedRect: labelRect, xRadius: 4, yRadius: 4).fill()
    label.draw(at: NSPoint(x: 180 - lSize.width / 2, y: 240 - iconPixelSize / 2 - 11), withAttributes: labelAttrs)
}

let appsFolderIcon = NSWorkspace.shared.icon(forFile: "/Applications")
let appsRect = NSRect(x: 480 - iconPixelSize / 2, y: 240 - iconPixelSize / 2 + 10, width: iconPixelSize, height: iconPixelSize)
appsFolderIcon.draw(in: appsRect, from: .zero, operation: .sourceOver, fraction: 1.0)

let appsLabel = "Applications"
let alSize = appsLabel.size(withAttributes: labelAttrs)
let appsLabelRect = NSRect(x: 480 - alSize.width / 2 - 6, y: 240 - iconPixelSize / 2 - 12, width: alSize.width + 12, height: alSize.height + 2)
NSColor.black.withAlphaComponent(0.4).set()
NSBezierPath(roundedRect: appsLabelRect, xRadius: 4, yRadius: 4).fill()
appsLabel.draw(at: NSPoint(x: 480 - alSize.width / 2, y: 240 - iconPixelSize / 2 - 11), withAttributes: labelAttrs)

NSGraphicsContext.restoreGraphicsState()

guard let mockupPngData = mockupRep.representation(using: .png, properties: [:]) else {
    fatalError("Failed to encode mockup PNG")
}
try FileManager.default.createDirectory(atPath: "\(currentDir)/assets", withIntermediateDirectories: true)
try mockupPngData.write(to: URL(fileURLWithPath: previewMockupPath))
print("Saved preview mockup to \(previewMockupPath)")
