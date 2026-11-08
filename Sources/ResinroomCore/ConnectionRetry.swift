import Foundation

/// Three quick attempts, then a quiet try every 10 s until connected or cancelled.
public struct ConnectionRetry: Sendable {
    public private(set) var failures = 0
    public var isOffline: Bool { failures >= 3 }
    public static let attemptTimeout: TimeInterval = 8
    public init() {}
    public mutating func failed() -> TimeInterval {
        failures = min(failures+1,3)
        return failures == 1 ? 2 : (failures == 2 ? 4 : 10)
    }
    public mutating func reset() { failures = 0 }
}
