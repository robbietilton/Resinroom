import XCTest
@testable import ResinroomCore

final class LayerIssueGroupTests: XCTestCase {
    func testManyLocationsAndIssueKindsProduceOneRowPerLayer() {
        let warnings = (0..<120).map { LayerIssueGroup.Finding(layer: 421, message: "Unreached surface", isError: false,
                                                              location: SIMD2(Double($0)/120, 0.25)) }
        let groups = LayerIssueGroup.grouped(warnings + [.init(layer: 421, message: "Unsupported island", isError: true, location: [0.1, 0.8]),
                                                        .init(layer: 12, message: "Empty layer", isError: false)])
        XCTAssertEqual(groups.map(\.layer), [12,421])
        XCTAssertEqual(groups[1].id, "layer-421")
        XCTAssertTrue(groups[1].isError)
        XCTAssertEqual(groups[1].summary, "Unreached surface × 120 · Unsupported island")
        XCTAssertEqual(groups[1].locations.count, 121)
    }
    func testLocationsDeduplicateAndRejectInvalidCoordinatesWithoutLosingMessages() {
        let points: [SIMD2<Double>] = [[0.2,0.3], [0.2,0.3], [-0.01,0.5], [0.5,1.01], [.nan,0.5], [.infinity,0.5], [0,1]]
        let groups = LayerIssueGroup.grouped(points.map { .init(layer: 5, message: "Surface", isError: false, location: $0) })
        XCTAssertEqual(groups[0].locations, [[0.2,0.3], [0,1]])
        XCTAssertEqual(groups[0].summary, "Surface × 7")
        XCTAssertFalse(groups[0].isError)
    }
    func testLocationlessIssuesRemainNavigableAndLayerIDsAreStable() {
        let first = LayerIssueGroup.grouped([.init(layer: 1, message: "Warning", isError: false)])
        let second = LayerIssueGroup.grouped([.init(layer: 1, message: "Warning", isError: false), .init(layer: 1, message: "New finding", isError: true)])
        XCTAssertEqual(first[0].id, second[0].id)
        XCTAssertTrue(first[0].locations.isEmpty)
        XCTAssertTrue(second[0].isError)
        XCTAssertTrue(LayerIssueGroup.grouped([]).isEmpty)
    }
}
