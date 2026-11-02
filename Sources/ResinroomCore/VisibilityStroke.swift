import Foundation

/// A drag paints one fixed visibility state, visiting each object at most once.
public struct VisibilityStroke {
    public let visible: Bool
    private var visited: Set<UUID> = []
    public init(startingVisible: Bool) { visible = !startingVisible }
    public mutating func visit(_ id: UUID) -> Bool { visited.insert(id).inserted }
    /// Segment/rectangle intersection catches eyes crossed between sparse drag events.
    public static func crosses(from start:SIMD2<Double>,to end:SIMD2<Double>,minimum:SIMD2<Double>,maximum:SIMD2<Double>) -> Bool {
        var low = 0.0,high = 1.0
        let delta = end-start
        for axis in 0..<2 {
            if abs(delta[axis]) < 1e-12 {
                if start[axis] < minimum[axis] || start[axis] > maximum[axis] { return false }
            } else {
                let a = (minimum[axis]-start[axis])/delta[axis],b = (maximum[axis]-start[axis])/delta[axis]
                low = max(low,min(a,b)); high = min(high,max(a,b))
                if low > high { return false }
            }
        }
        return true
    }
}
