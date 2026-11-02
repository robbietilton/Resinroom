import XCTest
@testable import ResinroomCore

final class ConnectionRetryTests: XCTestCase {
    func testStartupThenOfflineCadenceAndReset() {
        var policy = ConnectionRetry()
        XCTAssertFalse(policy.isOffline)
        XCTAssertEqual(policy.failed(),5); XCTAssertFalse(policy.isOffline)
        XCTAssertEqual(policy.failed(),15); XCTAssertFalse(policy.isOffline)
        XCTAssertEqual(policy.failed(),60); XCTAssertTrue(policy.isOffline)
        for _ in 0..<100 { XCTAssertEqual(policy.failed(),60) }
        XCTAssertEqual(policy.failures,3)
        policy.reset(); XCTAssertFalse(policy.isOffline)
        XCTAssertEqual(policy.failed(),5)
        XCTAssertEqual(ConnectionRetry.attemptTimeout,20)
    }
}
