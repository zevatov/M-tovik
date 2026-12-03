import SwiftUI
import AppKit

/// Blurred `NSVisualEffectView` wrapper matching ReTypeR / SingAR's dark `.hudWindow` style.
public struct VisualEffectBackgroundView: NSViewRepresentable {
    public let material: NSVisualEffectView.Material
    public let blendingMode: NSVisualEffectView.BlendingMode

    public init(
        material: NSVisualEffectView.Material = .hudWindow,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    ) {
        self.material = material
        self.blendingMode = blendingMode
    }

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.appearance = NSAppearance(named: .darkAqua)
    }
}

/// Native macOS-style Glass HUD sized 1:1 to the physical trackpad, styled in
/// the SingAR / ReTypeR dark luxury aesthetic.
public struct KeyboardCanvasView: View {
    @ObservedObject var hudState: HUDState

    public init(hudState: HUDState) {
        self.hudState = hudState
    }

    private var statusDotColor: Color {
        switch hudState.fsmState {
        case .idle: return .gray
        case .cornerArmed, .exitArmed: return .brandAmber
        case .keyboard: return .brandGreen
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            titleBar
                .frame(height: TrackpadPhysicalSizer.titleBarHeight)

            GeometryReader { geo in
                trackpadSurface(in: geo.size)
            }
            .padding(.horizontal, TrackpadPhysicalSizer.surfacePadding)
            .padding(.bottom, TrackpadPhysicalSizer.surfacePadding)
        }
        .background(
            ZStack {
                VisualEffectBackgroundView(material: .hudWindow, blendingMode: .behindWindow)
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(red: 0.08, green: 0.08, blue: 0.10).opacity(0.84))
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var titleBar: some View {
        ZStack {
            // Left space reserved for the interactive child close button (`×`).
            HStack(spacing: 6) {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 7, height: 7)
                Text("M-tovik")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.92))
            }

            if let banner = hudState.statusBanner, !banner.isEmpty {
                HStack {
                    Spacer()
                    HStack(spacing: 4) {
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 9, weight: .semibold))
                        Text(banner)
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundColor(.brandAmber)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.brandAmber.opacity(0.16))
                    .cornerRadius(6)
                    .padding(.trailing, 10)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func trackpadSurface(in size: CGSize) -> some View {
        let splitRatio = hudState.splitZoneProfile.usesTopStrip ? hudState.splitY : 1.0
        let mouseHeight = size.height * (1.0 - splitRatio)
        let keyboardHeight = size.height * splitRatio
        let layout = KeyboardLayout.layout(language: hudState.keyboardLanguage, layer: hudState.keyboardLayer)

        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.brandStart.opacity(0.76))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.white.opacity(0.10), lineWidth: 1)
                )

            VStack(spacing: 0) {
                if hudState.splitZoneProfile.usesTopStrip {
                    ZStack {
                        Rectangle()
                            .fill(Color.accentColor.opacity(0.14))
                        Rectangle()
                            .fill(Color.accentColor.opacity(0.45))
                            .frame(height: 1)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                    .frame(height: mouseHeight)
                }

                keyboardGrid(layout: layout, in: CGSize(width: size.width, height: keyboardHeight))
                    .frame(width: size.width, height: keyboardHeight)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            if hudState.launchTriggerMode == .cornerArc {
                cornerPocketOverlay(in: size)
            }

            ForEach(hudState.recentTaps) { tap in
                let px = tap.x * size.width
                let py = (1.0 - tap.y) * size.height
                Circle()
                    .stroke(Color.accentColor.opacity(0.70), lineWidth: 1.5)
                    .frame(width: 22, height: 22)
                    .position(x: px, y: py)
            }

            if hudState.experimentalSwipeEnabled && hudState.activeSwipePoints.count >= 2 {
                swipeTrailOverlay(points: hudState.activeSwipePoints, in: size)
                    .frame(width: size.width, height: size.height)
            }

            ForEach(hudState.activeTouches) { touch in
                touchEllipse(for: touch, in: size)
            }
        }
    }

    private func keyboardGrid(layout: KeyboardLayout, in size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(layout.keys) { key in
                let rect = CGRect(
                    x: key.rect.minX * size.width + 2.5,
                    y: (1.0 - key.rect.maxY) * size.height + 2.5,
                    width: max(4, key.rect.width * size.width - 5),
                    height: max(4, key.rect.height * size.height - 5)
                )
                keyView(for: key, rect: rect)
                    .position(x: rect.midX, y: rect.midY)
            }
        }
    }

    @ViewBuilder
    private func keyView(for key: KeySpec, rect: CGRect) -> some View {
        let isHighlighted = hudState.highlightedKeyID == key.id

        if case .candidate(let idx) = key.action {
            let candidate = hudState.candidates.indices.contains(idx) ? hudState.candidates[idx] : nil
            let isAutoWinner = (idx == 0 && candidate != nil && candidate?.text.lowercased() != hudState.rawCurrentWord.lowercased())

            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isHighlighted
                            ? Color.accentColor.opacity(0.38)
                            : (isAutoWinner ? Color.accentColor.opacity(0.18) : Color.white.opacity(0.05))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(isAutoWinner ? Color.accentColor.opacity(0.60) : Color.white.opacity(0.08), lineWidth: 1)
                    )

                Text(candidate?.text ?? "")
                    .font(.system(size: max(10, min(15, rect.height * 0.42)), weight: isAutoWinner ? .semibold : .medium))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
            }
            .frame(width: rect.width, height: rect.height)
        } else {
            let isSpecial: Bool = {
                switch key.action {
                case .character, .space: return false
                default: return true
                }
            }()

            let isShiftActive = (key.action == .shift && hudState.shiftState.isShifted)
            let label = key.displayLabel(shifted: hudState.shiftState.isShifted)
            let bgColor: Color = {
                if isHighlighted { return Color.accentColor.opacity(0.58) }
                if isShiftActive { return Color.brandGreen.opacity(0.35) }
                return isSpecial ? Color.white.opacity(0.10) : Color.white.opacity(0.15)
            }()

            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(bgColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(
                                isHighlighted ? Color.accentColor : Color.white.opacity(0.10),
                                lineWidth: isHighlighted ? 1.5 : 0.8
                            )
                    )

                if hudState.showKeyLabels {
                    let fontSize = key.action == .space
                        ? max(9, min(14, rect.height * 0.34))
                        : max(10, min(18, rect.height * 0.42))
                    Text(label)
                        .font(.system(size: fontSize, weight: isSpecial ? .semibold : .medium))
                        .foregroundColor(.white)
                        .lineLimit(1)
                }
            }
            .frame(width: rect.width, height: rect.height)
        }
    }

    private func cornerPocketOverlay(in size: CGSize) -> some View {
        let pocketW = size.width * hudState.cornerPocketWidth
        let pocketH = size.height * hudState.cornerPocketHeight
        let isArmed: Bool
        let progress: Double
        switch hudState.fsmState {
        case .cornerArmed(_, let p), .exitArmed(_, let p):
            isArmed = true
            progress = p
        default:
            isArmed = false
            progress = 0
        }

        let xCenter = hudState.activationCorner.isRightEdge
            ? (size.width - pocketW / 2.0)
            : (pocketW / 2.0)
        let yCenter = hudState.activationCorner.isTopEdge
            ? (pocketH / 2.0)
            : (size.height - pocketH / 2.0)

        return ZStack {
            if isArmed {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.brandAmber, style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.brandAmber.opacity(0.22))
                    )
                    .frame(width: pocketW, height: pocketH)

                Circle()
                    .trim(from: 0, to: max(0.08, progress))
                    .stroke(Color.brandAmber, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .frame(width: 28, height: 28)
                    .rotationEffect(.degrees(-90))
            } else {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .frame(width: pocketW, height: pocketH)
            }
        }
        .position(x: xCenter, y: yCenter)
    }

    private func swipeTrailOverlay(points: [CGPoint], in size: CGSize) -> some View {
        let converted = points.map { pt in
            CGPoint(x: pt.x * size.width, y: (1.0 - pt.y) * size.height)
        }
        return ZStack {
            Path { path in
                guard let first = converted.first else { return }
                path.move(to: first)
                for pt in converted.dropFirst() {
                    path.addLine(to: pt)
                }
            }
            .stroke(
                Color.accentColor.opacity(0.38),
                style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round)
            )
            .blur(radius: 3)

            Path { path in
                guard let first = converted.first else { return }
                path.move(to: first)
                for pt in converted.dropFirst() {
                    path.addLine(to: pt)
                }
            }
            .stroke(
                Color.accentColor,
                style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round)
            )
        }
    }

    private func touchEllipse(for touch: TouchPoint, in size: CGSize) -> some View {
        let px = touch.x * size.width
        let py = (1.0 - touch.y) * size.height
        let role = hudState.fingerRoles[touch.id]
        let isDeepPress = hudState.forceTouchShiftEnabled && touch.pressure >= 1.6
        let color: Color = {
            if isDeepPress { return .brandAmber }
            switch role {
            case .mouseStrip: return .brandAccent
            case .scroll: return .brandViolet
            case .keyboard: return .brandGreen
            case .ignored: return .brandAmber
            case nil: return .white
            }
        }()

        return Circle()
            .fill(color.opacity(isDeepPress ? 0.45 : 0.28))
            .overlay(Circle().stroke(color, lineWidth: isDeepPress ? 2.5 : 1.5))
            .frame(width: isDeepPress ? 26 : 18, height: isDeepPress ? 26 : 18)
            .position(x: px, y: py)
    }
}
