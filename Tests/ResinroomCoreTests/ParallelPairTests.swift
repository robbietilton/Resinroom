import XCTest
@testable import ResinroomCore

final class ParallelPairTests: XCTestCase {
    /// 1.2 could stop here: the queue still held the second half's closure for a moment after it had finished.
    func testSecondHalfIsLetGoBeforeReturning() {
        DispatchQueue.concurrentPerform(iterations: 6) { worker in
            for k in 0..<50_000 {
                let sum = try? Parallel.pair(concurrently: true, { k }, { worker + k })
                if sum?.0 != k || sum?.1 != worker + k { XCTFail("Wrong result"); return }
            }
        }
    }
    func testErrorsFromEitherHalf() {
        struct Stop: Error {}
        XCTAssertThrowsError(try Parallel.pair(concurrently: true, { throw Stop() }, { 1 }))
        XCTAssertThrowsError(try Parallel.pair(concurrently: true, { 1 }, { throw Stop() }))
    }
}
