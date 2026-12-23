import XCTest
@testable import ResinroomCore

final class PrinterMatchTests: XCTestCase {
    private typealias C = PrinterMatch.Candidate
    private let old = "192.168.4.21", new = "192.168.4.108"

    func testFollowsTheSameIDToItsNewAddress() {
        XCTAssertEqual(PrinterMatch.decide(id: "a", host: old, candidates: [C(host: "192.168.4.9", id: "b"), C(host: new, id: "a")]), .move(new))
        XCTAssertEqual(PrinterMatch.decide(id: "a", host: old, candidates: [C(host: old, id: "b"), C(host: new, id: "a")]), .move(new))
    }
    func testNeverMovesToAnotherPrinter() {
        XCTAssertEqual(PrinterMatch.decide(id: "a", host: old, candidates: [C(host: new, id: "b")]), .none)
        XCTAssertEqual(PrinterMatch.decide(id: "a", host: old, candidates: []), .none)
        XCTAssertEqual(PrinterMatch.decide(id: "a", host: old, candidates: [C(host: old, id: "a")]), .none)
        XCTAssertEqual(PrinterMatch.decide(id: "a", host: old, candidates: [C(host: new, id: "a"), C(host: "192.168.4.9", id: "a")]), .none)
    }
    func testAsksWhenItCannotBeSure() {
        XCTAssertEqual(PrinterMatch.decide(id: nil, host: old, candidates: [C(host: new, id: "b")]), .ask(new))
        XCTAssertEqual(PrinterMatch.decide(id: nil, host: old, candidates: [C(host: new, id: nil)]), .ask(new))
        XCTAssertEqual(PrinterMatch.decide(id: "a", host: old, candidates: [C(host: new, id: nil)]), .ask(new))
        XCTAssertEqual(PrinterMatch.decide(id: "a", host: old, candidates: [C(host: old, id: "b")]), .ask(old))
        XCTAssertEqual(PrinterMatch.decide(id: nil, host: old, candidates: [C(host: new, id: nil), C(host: "192.168.4.9", id: nil)]), .none)
    }
    func testOtherSavedPrintersAreNotOffered() {
        XCTAssertEqual(PrinterMatch.decide(id: nil, host: old, candidates: [C(host: new, id: nil)], otherHosts: [new]), .none)
        XCTAssertEqual(PrinterMatch.decide(id: nil, host: old, candidates: [C(host: new, id: "b")], otherIDs: ["b"]), .none)
    }
}
