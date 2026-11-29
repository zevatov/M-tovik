import XCTest
@testable import MTovik

final class TouchCoreTests: XCTestCase {
    func testRawMTTouchMatches64BitAppleABI() {
        XCTAssertEqual(MemoryLayout<RawMTTouch>.stride, 96)
        XCTAssertEqual(MemoryLayout<RawMTTouch>.alignment, 8)
    }

    func testTouchFrameActiveTouchesFiltering() {
        let t1 = TouchPoint(id: 1, x: 0.2, y: 0.3, state: .makeTouch, timestamp: 1.0)
        let t2 = TouchPoint(id: 2, x: 0.4, y: 0.5, state: .touching, timestamp: 1.0)
        let t3 = TouchPoint(id: 3, x: 0.6, y: 0.7, state: .breakTouch, timestamp: 1.0)
        let t4 = TouchPoint(id: 4, x: 0.8, y: 0.9, state: .hoverInRange, timestamp: 1.0)

        let frame = TouchFrame(deviceID: 1, frameNumber: 10, timestamp: 1.0, touches: [t1, t2, t3, t4])
        XCTAssertEqual(frame.activeTouches.map(\.id), [1, 2])
    }
}
