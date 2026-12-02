import Foundation
import AppKit
import CoreGraphics

let root = FileManager.default.currentDirectoryPath
let assetsDir = "\(root)/assets"
let scale: CGFloat = 2.0

func makeBitmap(_ size: NSSize) -> NSBitmapImageRep {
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

func savePNG(_ rep: NSBitmapImageRep, to path: String) {
    if let data = rep.representation(using: .png, properties: [:]) {
        try? data.write(to: URL(fileURLWithPath: path))
        print("Saved \(path)")
    }
}

let accentBlue = NSColor(calibratedRed: 0.04, green: 0.52, blue: 1.0, alpha: 1.0)
let logoGreenStart = NSColor(calibratedRed: 0.09, green: 0.68, blue: 0.36, alpha: 1.0)
let logoGreenEnd = NSColor(calibratedRed: 0.16, green: 0.84, blue: 0.48, alpha: 1.0)
let statusGreen = NSColor(calibratedRed: 0.16, green: 0.78, blue: 0.44, alpha: 1.0)
let darkBg = NSColor(calibratedRed: 0.115, green: 0.115, blue: 0.13, alpha: 1.0)
let cardBg = NSColor(calibratedWhite: 1.0, alpha: 0.055)
let cardBorder = NSColor(calibratedWhite: 1.0, alpha: 0.10)
let dividerColor = NSColor(calibratedWhite: 1.0, alpha: 0.10)
let mutedText = NSColor(calibratedWhite: 1.0, alpha: 0.60)
let primaryText = NSColor(calibratedWhite: 1.0, alpha: 0.94)

func drawSymbol(_ name: String, rect: NSRect, pointSize: CGFloat, weight: NSFont.Weight = .medium, color: NSColor) {
    let cfg = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
        .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
    if let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
        let s = img.size
        let target = NSRect(x: rect.midX - s.width / 2, y: rect.midY - s.height / 2, width: s.width, height: s.height)
        img.draw(in: target)
    }
}

func drawSwitch(x: CGFloat, y: CGFloat, isOn: Bool) {
    let w: CGFloat = 34, h: CGFloat = 18
    let pill = NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: h / 2, yRadius: h / 2)
    (isOn ? accentBlue : NSColor(calibratedWhite: 1.0, alpha: 0.18)).setFill()
    pill.fill()
    let knobD: CGFloat = 14
    let knobX = isOn ? (x + w - knobD - 2) : (x + 2)
    NSColor.white.setFill()
    NSBezierPath(ovalIn: NSRect(x: knobX, y: y + 2, width: knobD, height: knobD)).fill()
}

func drawSlider(x: CGFloat, y: CGFloat, width: CGFloat, value: CGFloat) {
    let trackY = y + 6
    let trackH: CGFloat = 4
    NSColor(calibratedWhite: 1.0, alpha: 0.18).setFill()
    NSBezierPath(roundedRect: NSRect(x: x, y: trackY, width: width, height: trackH), xRadius: 2, yRadius: 2).fill()

    let fillW = width * value
    accentBlue.setFill()
    NSBezierPath(roundedRect: NSRect(x: x, y: trackY, width: fillW, height: trackH), xRadius: 2, yRadius: 2).fill()

    let knobR: CGFloat = 7
    let knobX = x + fillW - knobR
    NSColor.white.setFill()
    NSBezierPath(ovalIn: NSRect(x: knobX, y: trackY + trackH / 2 - knobR, width: knobR * 2, height: knobR * 2)).fill()
}

func drawDropdown(x: CGFloat, y: CGFloat, width: CGFloat, text: String) {
    let h: CGFloat = 24
    let r = NSRect(x: x, y: y, width: width, height: h)
    NSColor(calibratedWhite: 1.0, alpha: 0.09).setFill()
    NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).fill()
    NSColor(calibratedWhite: 1.0, alpha: 0.15).setStroke()
    NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).stroke()
    text.draw(at: NSPoint(x: x + 9, y: y + 5), withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: primaryText])
    drawSymbol("chevron.up.chevron.down", rect: NSRect(x: r.maxX - 18, y: y, width: 14, height: h), pointSize: 9, weight: .semibold, color: mutedText)
}

// MARK: - 1. Render menubar_popover.png
do {
    let size = NSSize(width: 320, height: 328)
    let rep = makeBitmap(size)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)!

    let box = NSRect(x: 10, y: 10, width: 300, height: 298)
    let popPath = NSBezierPath(roundedRect: box, xRadius: 14, yRadius: 14)
    darkBg.setFill()
    popPath.fill()
    NSColor(calibratedWhite: 1.0, alpha: 0.16).setStroke()
    popPath.lineWidth = 1.0
    popPath.stroke()

    // Popover top triangle caret
    let caret = NSBezierPath()
    caret.move(to: NSPoint(x: 152, y: box.maxY))
    caret.line(to: NSPoint(x: 160, y: box.maxY + 9))
    caret.line(to: NSPoint(x: 168, y: box.maxY))
    caret.close()
    darkBg.setFill()
    caret.fill()

    // Header: green circle logo + M-tovik v1.0.1 + Play & Power
    let logoRect = NSRect(x: 24, y: box.maxY - 48, width: 32, height: 32)
    NSGradient(starting: logoGreenStart, ending: logoGreenEnd)?.draw(in: NSBezierPath(ovalIn: logoRect), angle: -45)
    drawSymbol("hand.draw", rect: logoRect, pointSize: 14, weight: .bold, color: .white)
    // Status dot
    let dotRect = NSRect(x: logoRect.maxX - 7, y: logoRect.minY - 1, width: 9, height: 9)
    darkBg.setFill()
    NSBezierPath(ovalIn: dotRect.insetBy(dx: -1.5, dy: -1.5)).fill()
    statusGreen.setFill()
    NSBezierPath(ovalIn: dotRect).fill()

    "M-tovik".draw(at: NSPoint(x: 66, y: box.maxY - 32), withAttributes: [.font: NSFont.systemFont(ofSize: 14, weight: .bold), .foregroundColor: primaryText])
    "v1.0.1".draw(at: NSPoint(x: 122, y: box.maxY - 30), withAttributes: [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: mutedText])
    "Работает (IDLE)".draw(at: NSPoint(x: 66, y: box.maxY - 47), withAttributes: [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: mutedText])

    let playRect = NSRect(x: 242, y: box.maxY - 44, width: 26, height: 26)
    statusGreen.withAlphaComponent(0.16).setFill()
    NSBezierPath(ovalIn: playRect).fill()
    drawSymbol("play.fill", rect: playRect, pointSize: 10.5, weight: .bold, color: statusGreen)

    let powerRect = NSRect(x: 274, y: box.maxY - 44, width: 26, height: 26)
    cardBg.setFill()
    NSBezierPath(ovalIn: powerRect).fill()
    drawSymbol("power", rect: powerRect, pointSize: 11, weight: .semibold, color: mutedText)

    dividerColor.setFill()
    NSRect(x: 24, y: box.maxY - 58, width: 272, height: 1).fill()

    // Quick controls card
    let cardRect = NSRect(x: 24, y: 60, width: 272, height: 180)
    cardBg.setFill()
    NSBezierPath(roundedRect: cardRect, xRadius: 8, yRadius: 8).fill()

    // Row 1: Язык EN / RU
    drawSymbol("globe", rect: NSRect(x: 34, y: 214, width: 14, height: 14), pointSize: 11, color: mutedText)
    "Язык".draw(at: NSPoint(x: 54, y: 214), withAttributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: mutedText])
    let enRect = NSRect(x: 222, y: 211, width: 30, height: 20)
    accentBlue.withAlphaComponent(0.24).setFill()
    NSBezierPath(roundedRect: enRect, xRadius: 5, yRadius: 5).fill()
    "EN".draw(at: NSPoint(x: 229, y: 214), withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: primaryText])
    let ruRect = NSRect(x: 256, y: 211, width: 30, height: 20)
    NSColor(calibratedWhite: 1.0, alpha: 0.08).setFill()
    NSBezierPath(roundedRect: ruRect, xRadius: 5, yRadius: 5).fill()
    "RU".draw(at: NSPoint(x: 263, y: 214), withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: mutedText])

    dividerColor.setFill()
    NSRect(x: 34, y: 202, width: 252, height: 1).fill()

    // Row 2: Запуск
    drawSymbol("hand.point.up.left", rect: NSRect(x: 34, y: 176, width: 14, height: 14), pointSize: 11, color: mutedText)
    "Запуск".draw(at: NSPoint(x: 54, y: 176), withAttributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: mutedText])
    drawDropdown(x: 168, y: 171, width: 118, text: "Угол: Прав. низ")

    dividerColor.setFill()
    NSRect(x: 34, y: 162, width: 252, height: 1).fill()

    // Row 3: Мышь slider (no ticks!) + 35%
    drawSymbol("computermouse", rect: NSRect(x: 34, y: 136, width: 14, height: 14), pointSize: 11, color: mutedText)
    "Мышь".draw(at: NSPoint(x: 54, y: 136), withAttributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: mutedText])
    drawSlider(x: 102, y: 135, width: 144, value: 0.74)
    "35%".draw(at: NSPoint(x: 256, y: 136), withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold), .foregroundColor: accentBlue])

    dividerColor.setFill()
    NSRect(x: 34, y: 122, width: 252, height: 1).fill()

    // Row 4: Режим жестов (Свайп) + Сила
    "Режим жестов (Свайп)".draw(at: NSPoint(x: 34, y: 97), withAttributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: primaryText])
    drawSwitch(x: 252, y: 95, isOn: false)
    "Сила".draw(at: NSPoint(x: 34, y: 71), withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: mutedText])
    drawSlider(x: 78, y: 70, width: 168, value: 0.50)
    "60%".draw(at: NSPoint(x: 256, y: 71), withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium), .foregroundColor: mutedText])

    // Footer buttons
    dividerColor.setFill()
    NSRect(x: 24, y: 50, width: 272, height: 1).fill()
    let leftBtn = NSRect(x: 24, y: 18, width: 132, height: 24)
    cardBg.setFill()
    NSBezierPath(roundedRect: leftBtn, xRadius: 6, yRadius: 6).fill()
    drawSymbol("keyboard", rect: NSRect(x: 42, y: 23, width: 14, height: 14), pointSize: 11, color: primaryText)
    "Клавиатура".draw(at: NSPoint(x: 62, y: 23), withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: primaryText])

    let rightBtn = NSRect(x: 164, y: 18, width: 132, height: 24)
    cardBg.setFill()
    NSBezierPath(roundedRect: rightBtn, xRadius: 6, yRadius: 6).fill()
    drawSymbol("gearshape", rect: NSRect(x: 184, y: 23, width: 14, height: 14), pointSize: 11, color: primaryText)
    "Настройки".draw(at: NSPoint(x: 204, y: 23), withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: primaryText])

    NSGraphicsContext.restoreGraphicsState()
    savePNG(rep, to: "\(assetsDir)/menubar_popover.png")
}

// MARK: - 2. Render settings_preview.png
do {
    let size = NSSize(width: 530, height: 615)
    let rep = makeBitmap(size)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)!

    let bgRect = NSRect(origin: .zero, size: size)
    let winClip = NSBezierPath(roundedRect: bgRect, xRadius: 12, yRadius: 12)
    winClip.addClip()
    darkBg.setFill()
    bgRect.fill()

    // Header: green squircle icon + title + GitHub button
    let badgeRect = NSRect(x: 20, y: size.height - 64, width: 44, height: 44)
    NSGradient(starting: logoGreenStart, ending: logoGreenEnd)?.draw(in: NSBezierPath(roundedRect: badgeRect, xRadius: 11, yRadius: 11), angle: -45)
    drawSymbol("hand.draw", rect: badgeRect, pointSize: 20, weight: .bold, color: .white)

    "M-tovik".draw(at: NSPoint(x: 76, y: size.height - 42), withAttributes: [.font: NSFont.systemFont(ofSize: 18, weight: .bold), .foregroundColor: primaryText])
    "Бесшумная виртуальная клавиатура на трекпаде • v1.0.1".draw(
        at: NSPoint(x: 76, y: size.height - 59),
        withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: mutedText]
    )

    let ghBtn = NSRect(x: size.width - 84, y: size.height - 52, width: 64, height: 22)
    NSColor(calibratedWhite: 1.0, alpha: 0.08).setFill()
    NSBezierPath(roundedRect: ghBtn, xRadius: 6, yRadius: 6).fill()
    drawSymbol("curlybraces", rect: NSRect(x: ghBtn.minX + 6, y: ghBtn.minY + 3, width: 14, height: 14), pointSize: 10.5, color: primaryText)
    "GitHub".draw(at: NSPoint(x: ghBtn.minX + 22, y: ghBtn.minY + 4), withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: primaryText])

    func drawCard(yTop: CGFloat, height: CGFloat, title: String, icon: String) -> NSRect {
        let r = NSRect(x: 20, y: yTop - height, width: size.width - 40, height: height)
        cardBg.setFill()
        NSBezierPath(roundedRect: r, xRadius: 12, yRadius: 12).fill()
        cardBorder.setStroke()
        NSBezierPath(roundedRect: r, xRadius: 12, yRadius: 12).stroke()
        drawSymbol(icon, rect: NSRect(x: r.minX + 14, y: r.maxY - 29, width: 16, height: 16), pointSize: 12, weight: .semibold, color: accentBlue)
        title.draw(at: NSPoint(x: r.minX + 34, y: r.maxY - 28), withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: accentBlue])
        return r
    }

    // Card 1: Жест запуска и область мыши
    let c1 = drawCard(yTop: size.height - 82, height: 156, title: "Жест запуска и область мыши", icon: "rectangle.split.1x2")
    "Способ запуска".draw(at: NSPoint(x: c1.minX + 14, y: c1.maxY - 56), withAttributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: primaryText])
    drawDropdown(x: c1.maxX - 270, y: c1.maxY - 61, width: 256, text: "Дуга в углу трекпада")
    "Угол трекпада".draw(at: NSPoint(x: c1.minX + 14, y: c1.maxY - 86), withAttributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: primaryText])
    drawDropdown(x: c1.maxX - 270, y: c1.maxY - 91, width: 256, text: "Нижний правый")
    dividerColor.setFill(); NSRect(x: c1.minX + 14, y: c1.maxY - 101, width: c1.width - 28, height: 1).fill()
    "Профиль зоны мыши".draw(at: NSPoint(x: c1.minX + 14, y: c1.maxY - 122), withAttributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: primaryText])
    drawDropdown(x: c1.maxX - 270, y: c1.maxY - 127, width: 256, text: "Профиль C: Гибрид (полоса + 2 пальца)")
    "Размер области мыши".draw(at: NSPoint(x: c1.minX + 14, y: c1.minY + 11), withAttributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: primaryText])
    drawSlider(x: c1.minX + 165, y: c1.minY + 10, width: c1.width - 224, value: 0.74)
    "35%".draw(at: NSPoint(x: c1.maxX - 44, y: c1.minY + 11), withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold), .foregroundColor: accentBlue])

    // Card 2: Трекпад и тактильный отклик
    let c2 = drawCard(yTop: c1.minY - 14, height: 96, title: "Трекпад и тактильный отклик", icon: "hand.tap")
    "Модель трекпада".draw(at: NSPoint(x: c2.minX + 14, y: c2.maxY - 56), withAttributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: primaryText])
    drawDropdown(x: c2.maxX - 270, y: c2.maxY - 61, width: 256, text: "Авто (по железу)")
    dividerColor.setFill(); NSRect(x: c2.minX + 14, y: c2.maxY - 69, width: c2.width - 28, height: 1).fill()
    "Тактильный отклик Taptic Engine".draw(at: NSPoint(x: c2.minX + 14, y: c2.minY + 11), withAttributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: primaryText])
    drawSwitch(x: c2.maxX - 48, y: c2.minY + 10, isOn: true)

    // Card 3: Отображение и режимы ввода
    let c3 = drawCard(yTop: c2.minY - 14, height: 132, title: "Отображение и режимы ввода", icon: "keyboard")
    "Показывать буквы на клавишах HUD".draw(at: NSPoint(x: c3.minX + 14, y: c3.maxY - 54), withAttributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: primaryText])
    drawSwitch(x: c3.maxX - 48, y: c3.maxY - 56, isOn: true)
    "Режим ввода жестами (CoreML + DTW)".draw(at: NSPoint(x: c3.minX + 14, y: c3.maxY - 80), withAttributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: primaryText])
    drawSwitch(x: c3.maxX - 48, y: c3.maxY - 82, isOn: false)
    "Force Touch Shift (сильное нажатие = заглавная)".draw(at: NSPoint(x: c3.minX + 14, y: c3.maxY - 104), withAttributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: primaryText])
    drawSwitch(x: c3.maxX - 48, y: c3.maxY - 106, isOn: false)
    "Показывать HUD в режиме ожидания (IDLE)".draw(at: NSPoint(x: c3.minX + 14, y: c3.minY + 10), withAttributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: primaryText])
    drawSwitch(x: c3.maxX - 48, y: c3.minY + 8, isOn: false)

    // Card 4: Статистика ввода (3 tiles)
    let c4 = drawCard(yTop: c3.minY - 14, height: 100, title: "Статистика ввода", icon: "chart.bar")
    let tiles: [(String, String, String)] = [
        ("Символы", "1 284", "character.textbox"),
        ("Слова", "218", "text.word.spacing"),
        ("Нажатия", "1 412", "hand.tap")
    ]
    let tileW = (c4.width - 28 - 16) / 3
    for (idx, tile) in tiles.enumerated() {
        let tx = c4.minX + 14 + CGFloat(idx) * (tileW + 8)
        let tr = NSRect(x: tx, y: c4.minY + 12, width: tileW, height: 52)
        NSColor(calibratedWhite: 1.0, alpha: 0.04).setFill()
        NSBezierPath(roundedRect: tr, xRadius: 8, yRadius: 8).fill()
        drawSymbol(tile.2, rect: NSRect(x: tr.minX + 8, y: tr.maxY - 22, width: 14, height: 14), pointSize: 10.5, color: accentBlue)
        tile.0.draw(at: NSPoint(x: tr.minX + 26, y: tr.maxY - 20), withAttributes: [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: mutedText])
        tile.1.draw(at: NSPoint(x: tr.minX + 10, y: tr.minY + 9), withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 17, weight: .bold), .foregroundColor: primaryText])
    }

    NSGraphicsContext.restoreGraphicsState()
    savePNG(rep, to: "\(assetsDir)/settings_preview.png")
}
