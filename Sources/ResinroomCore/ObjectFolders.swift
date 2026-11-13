import Foundation

/// A named set of parts in the objects list. It only organises the list: each part in it is still its own part on the
/// plate, with its own supports, checks and position. One level only; folders don't hold folders.
public struct ObjectFolder: Codable, Sendable, Identifiable, Equatable {
    public var id = UUID()
    public var name: String
    /// Shown as a single line, its parts tucked away.
    public var isCollapsed = false
    public init(name: String) { self.name = name }

    /// Keeps the list consistent after any change: a folder's parts sit together where its first part is, in their
    /// order; a part naming a folder that's gone leaves it; a folder with no parts left goes.
    public static func tidy(_ objects: inout [SceneObject], _ folders: inout [ObjectFolder]) {
        let known = Set(folders.map(\.id))
        for i in objects.indices where objects[i].folder.map({ !known.contains($0) }) == true { objects[i].folder = nil }
        var members: [UUID: [SceneObject]] = [:]
        for object in objects { if let folder = object.folder { members[folder, default: []].append(object) } }
        var placed = Set<UUID>(), ordered: [SceneObject] = []
        ordered.reserveCapacity(objects.count)
        for object in objects {
            guard let folder = object.folder else { ordered.append(object); continue }
            if placed.insert(folder).inserted { ordered += members[folder] ?? [] }
        }
        objects = ordered
        folders.removeAll { members[$0.id] == nil }
    }

    /// "Folder 1", "Folder 2"…: the lowest number not already used.
    public static func nextName(_ folders: [ObjectFolder]) -> String {
        let used = Set(folders.map(\.name))
        return (1...).lazy.map { "Folder \($0)" }.first { !used.contains($0) }!
    }
}
