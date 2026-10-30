import XCTest
@testable import ResinroomCore

final class SliceChecksTests: XCTestCase {
    func testEmptyLayerIsReported() {
        XCTAssertEqual(LayerRaster(width: 4, height: 4, pixels: Array(repeating: 0, count: 16)).basicIssues, ["Empty layer"])
    }
    func testInteriorExposureHasNoBasicWarning() {
        var pixels = Array(repeating: UInt8(0), count: 16); pixels[5] = 255
        XCTAssertTrue(LayerRaster(width: 4, height: 4, pixels: pixels).basicIssues.isEmpty)
    }
    func testEveryScreenEdgeDetectsEvenAntialiasedExposure() {
        for index in [1, 4, 7, 13] {
            var pixels = Array(repeating: UInt8(0), count: 16); pixels[index] = 1
            XCTAssertEqual(LayerRaster(width: 4, height: 4, pixels: pixels).basicIssues, ["Exposure touches the screen edge"])
        }
    }
}
