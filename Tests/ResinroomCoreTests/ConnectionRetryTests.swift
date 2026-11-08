import XCTest
@testable import ResinroomCore

final class ConnectionRetryTests: XCTestCase {
    func testStartupThenOfflineCadenceAndReset() {
        var policy = ConnectionRetry()
        XCTAssertFalse(policy.isOffline)
        XCTAssertEqual(policy.failed(),2); XCTAssertFalse(policy.isOffline)
        XCTAssertEqual(policy.failed(),4); XCTAssertFalse(policy.isOffline)
        XCTAssertEqual(policy.failed(),10); XCTAssertTrue(policy.isOffline)
        for _ in 0..<100 { XCTAssertEqual(policy.failed(),10) }
        XCTAssertEqual(policy.failures,3)
        policy.reset(); XCTAssertFalse(policy.isOffline)
        XCTAssertEqual(policy.failed(),2)
        XCTAssertEqual(ConnectionRetry.attemptTimeout,8)
    }
}
