import XCTest
import CoreGraphics
@testable import MTovik

final class PointerAccumulatorTests: XCTestCase {
    func testSubpixelAccumulationAvoidsQuantizationLoss() {
        var acc = PointerAccumulator()
        acc.sync(to: CGPoint(x: 100.0, y: 200.0), at: 1.0)

        let bounds = CGRect(x: 0, y: 0, width: 1440, height: 900)
        // Ten tiny 0.2pt steps that would individually round to 0 without subpixel accumulation
        var lastTo = CGPoint.zero
        for i in 1...10 {
            let t = 1.0 + Double(i) * 0.008
            if let step = acc.advance(dx: 0.2, dy: 0.2, at: t, bounds: bounds) {
                lastTo = step.to
            }
        }

        XCTAssertGreaterThan(lastTo.x, 102.0)
        XCTAssertGreaterThan(lastTo.y, 202.0)
    }

    func testNeedsResyncAfterIdlePause() {
        var acc = PointerAccumulator()
        acc.resyncIdleThreshold = 0.15
        acc.sync(to: CGPoint(x: 50, y: 50), at: 1.0)

        XCTAssertFalse(acc.needsResync(at: 1.05))
        XCTAssertTrue(acc.needsResync(at: 1.25))
    }

    func testClampsToVirtualDesktopBounds() {
        var acc = PointerAccumulator()
        let bounds = CGRect(x: 0, y: 0, width: 1000, height: 600)
        acc.sync(to: CGPoint(x: 995, y: 595), at: 1.0)

        let step = acc.advance(dx: 50, dy: 50, at: 1.008, bounds: bounds)
        XCTAssertEqual(step?.to.x, 999)
        XCTAssertEqual(step?.to.y, 599)
    }
}
