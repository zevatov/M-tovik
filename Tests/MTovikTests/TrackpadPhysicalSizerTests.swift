import XCTest
import CoreGraphics
@testable import MTovik

private final class ForceTouchMockInjector: TextInjecting {
    var text = ""
    func insertText(_ inserted: String) { text.append(inserted) }
    func pressBackspace(count: Int) { text.removeLast(min(count, text.count)) }
    func pressSpace() { text.append(" ") }
    func pressReturn() { text.append("\n") }
    func replaceTrailingCharacters(count: Int, with replacement: String) {
        pressBackspace(count: count)
        insertText(replacement)
    }
}

final class TrackpadPhysicalSizerTests: XCTestCase {
    func testExactPhysicalMillimetersToPointsOnMacBookProDisplay() {
        let trackpad = TrackpadDeviceInfo.defaultBuiltIn // 157.8 x 97.8 mm
        let size = TrackpadPhysicalSizer.surfacePointSize(
            for: trackpad,
            screenFrame: CGSize(width: 2056, height: 1329),
            displayPhysicalMM: CGSize(width: 344.7, height: 222.8),
            visibleFrame: CGSize(width: 2056, height: 1240)
        )

        XCTAssertEqual(size.width, 941, accuracy: 2.0)
        XCTAssertEqual(size.height, 583, accuracy: 2.0)
    }

    func testSmallDisplayClampsProportionallyPreservingAspectRatio() {
        let trackpad = TrackpadDeviceInfo(
            deviceID: 2,
            name: "Magic Trackpad",
            isBuiltIn: false,
            physicalWidthMM: 160.0,
            physicalHeightMM: 114.9
        )
        let size = TrackpadPhysicalSizer.surfacePointSize(
            for: trackpad,
            screenFrame: CGSize(width: 1280, height: 800),
            displayPhysicalMM: CGSize(width: 286.0, height: 179.0),
            visibleFrame: CGSize(width: 1280, height: 740)
        )

        let expectedRatio = 160.0 / 114.9
        let actualRatio = Double(size.width / size.height)
        XCTAssertEqual(actualRatio, expectedRatio, accuracy: 0.02)
        XCTAssertLessThanOrEqual(size.height, 740 * 0.72)
    }

    func testForceTouchShiftCapitalizesDeepPressOnlyWhenEnabled() {
        let injector = ForceTouchMockInjector()
        let session = TypingSessionController(initialLanguage: .en, injector: injector)
        let splitY = 0.65
        let keyA = KeyboardLayout.layout(language: .en, layer: .letters).characterKeyMap()["a"]!

        session.forceTouchShiftEnabled = false
        session.handleTap(
            trackpadX: Double(keyA.center.x),
            trackpadY: Double(keyA.center.y) * splitY,
            splitY: splitY,
            timestamp: 1.0,
            pressure: 2.2
        )
        XCTAssertEqual(injector.text, "a")

        session.forceTouchShiftEnabled = true
        session.handleTap(
            trackpadX: Double(keyA.center.x),
            trackpadY: Double(keyA.center.y) * splitY,
            splitY: splitY,
            timestamp: 1.2,
            pressure: 2.2
        )
        XCTAssertEqual(injector.text, "aA")
    }

    func testTrackpadModelPresetsProduceDistinctPhysicalSizes() {
        let fallback = TrackpadDeviceInfo.defaultBuiltIn
        let air13 = TrackpadModelPreset.macBookAir13.resolvedDeviceInfo(hardwareFallback: fallback)
        let pro14 = TrackpadModelPreset.macBookPro14.resolvedDeviceInfo(hardwareFallback: fallback)
        let pro16 = TrackpadModelPreset.macBookPro16.resolvedDeviceInfo(hardwareFallback: fallback)

        XCTAssertLessThan(air13.physicalWidthMM, pro14.physicalWidthMM)
        XCTAssertLessThan(pro14.physicalWidthMM, pro16.physicalWidthMM)
        XCTAssertEqual(TrackpadModelPreset.auto.resolvedDeviceInfo(hardwareFallback: fallback), fallback)
    }
}
