import Foundation

/// Three startup attempts, followed by quiet periodic checks until cancelled or connected.
public struct ConnectionRetry: Sendable {
    public private(set) var failures = 0
    public var isOffline: Bool { failures >= 3 }
    public static let attemptTimeout: TimeInterval = 20
    public init() {}
    public mutating func failed() -> TimeInterval {
        failures = min(failures+1,3)
        return failures == 1 ? 5 : (failures == 2 ? 15 : 60)
    }
    public mutating func reset() { failures = 0 }
}
