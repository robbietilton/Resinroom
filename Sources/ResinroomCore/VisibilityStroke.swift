import Foundation

/// A drag paints one fixed visibility state, visiting each object at most once.
public struct VisibilityStroke {
    public let visible: Bool
    private var visited: Set<UUID> = []
    public init(startingVisible: Bool) { visible = !startingVisible }
    public mutating func visit(_ id: UUID) -> Bool { visited.insert(id).inserted }
}
