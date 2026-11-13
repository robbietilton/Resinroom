import Foundation

/// A named set of parts in the objects list, like a layer group: it can be empty, and has its own place in the list.
/// It only organises the list: each part in it is still its own part on the plate, with its own supports, checks and
/// position. One level only; folders don't hold folders.
public struct ObjectFolder: Codable, Sendable, Identifiable, Equatable {
    public var id = UUID()
    public var name: String
    /// Shown as a single line, its parts tucked away.
    public var isCollapsed = false
    /// The folder's own eye. Hidden, it hides all its parts; shown, each part shows or not by its own eye.
    public var isVisible = true
    public init(name: String) { self.name = name }
    enum CodingKeys: String, CodingKey { case id, name, isCollapsed, isVisible }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        isCollapsed = try values.decodeIfPresent(Bool.self, forKey: .isCollapsed) ?? false
        isVisible = try values.decodeIfPresent(Bool.self, forKey: .isVisible) ?? true
    }

    /// "Folder 1", "Folder 2"…: the lowest number not already used.
    public static func nextName(_ folders: [ObjectFolder]) -> String {
        let used = Set(folders.map(\.name))
        return (1...).lazy.map { "Folder \($0)" }.first { !used.contains($0) }!
    }
}

/// The objects list's arrangement. `order` lists the top-level items (folders, and parts in no folder) from the top;
/// a folder's parts are listed in their order in the objects array. The objects array is kept in list order.
public enum ObjectList {
    /// Where something dropped in the list lands: at the top level before an item (a folder or a part; nil: at the end),
    /// or in a folder before one of its parts (nil: at its end).
    public enum Place: Equatable, Sendable {
        case top(before: UUID?)
        case inFolder(UUID, before: UUID?)
    }

    /// Keeps everything consistent after any change: a part naming a folder that's gone leaves it, the order lists each
    /// top-level item once (anything new goes at the end, a folder where its first part is), and the objects array
    /// follows the list. Empty folders stay.
    public static func tidy(_ objects: inout [SceneObject], _ folders: inout [ObjectFolder], _ order: inout [UUID]) {
        var seenFolders = Set<UUID>()
        folders.removeAll { !seenFolders.insert($0.id).inserted }
        let folderIDs = seenFolders, hidden = Set(folders.filter { !$0.isVisible }.map(\.id))
        for i in objects.indices {
            if objects[i].folder.map({ !folderIDs.contains($0) }) == true { objects[i].folder = nil }
            objects[i].hiddenByFolder = objects[i].folder.map(hidden.contains) ?? false
        }
        let topLevel = folderIDs.union(objects.filter { $0.folder == nil }.map(\.id))
        var seen = Set<UUID>()
        order = order.filter { topLevel.contains($0) && seen.insert($0).inserted }
        for object in objects {
            let id = object.folder ?? object.id
            if seen.insert(id).inserted { order.append(id) }
        }
        for folder in folders where seen.insert(folder.id).inserted { order.append(folder.id) }
        let members = Dictionary(grouping: objects.filter { $0.folder != nil }) { $0.folder! }
        // Part IDs are unique (projects with repeats are refused on reading); never trap if one slips through.
        let byID = Dictionary(objects.map { ($0.id, $0) }) { first, _ in first }
        objects = order.flatMap { id in folderIDs.contains(id) ? members[id] ?? [] : byID[id].map { [$0] } ?? [] }
    }

    /// Moves parts (in their list order) to `place`, taking them out of any folder they were in, or into one.
    public static func move(_ ids: [UUID], to place: Place,
                            _ objects: inout [SceneObject], _ folders: inout [ObjectFolder], _ order: inout [UUID]) {
        let moving = Set(ids)
        guard !moving.isEmpty else { return }
        var block = objects.filter { moving.contains($0.id) }
        insert(&block, at: place, skipping: moving, &objects, &folders, &order)
    }

    /// Puts new parts (copies) at `place`.
    public static func insert(_ copies: [SceneObject], at place: Place,
                              _ objects: inout [SceneObject], _ folders: inout [ObjectFolder], _ order: inout [UUID]) {
        var block = copies
        insert(&block, at: place, skipping: [], &objects, &folders, &order)
    }

    /// Moves a whole folder (or puts a new one, with `contents` as its parts) before a top-level item (nil: at the end).
    public static func placeFolder(_ folder: ObjectFolder, contents: [SceneObject] = [], before item: UUID?,
                                   _ objects: inout [SceneObject], _ folders: inout [ObjectFolder], _ order: inout [UUID]) {
        let target = resolve(item, in: order, skipping: [folder.id])
        if !folders.contains(where: { $0.id == folder.id }) { folders.append(folder) }
        objects += contents.map { var part = $0; part.folder = folder.id; return part }
        order.removeAll { $0 == folder.id }
        order.insert(folder.id, at: target.flatMap { order.firstIndex(of: $0) } ?? order.count)
        tidy(&objects, &folders, &order)
    }

    private static func insert(_ block: inout [SceneObject], at place: Place, skipping moving: Set<UUID>,
                               _ objects: inout [SceneObject], _ folders: inout [ObjectFolder], _ order: inout [UUID]) {
        switch place {
        case .top(let before):
            let target = resolve(before, in: order, skipping: moving)
            for i in block.indices { block[i].folder = nil }
            objects = objects.filter { !moving.contains($0.id) } + block
            order.removeAll { moving.contains($0) }
            order.insert(contentsOf: block.map(\.id), at: target.flatMap { order.firstIndex(of: $0) } ?? order.count)
        case .inFolder(let folder, let before):
            guard folders.contains(where: { $0.id == folder }) else { return }
            let parts = objects.filter { $0.folder == folder }.map(\.id)
            let target = resolve(before, in: parts, skipping: moving)
            for i in block.indices { block[i].folder = folder }
            var rest = objects.filter { !moving.contains($0.id) }
            let index = target.flatMap { id in rest.firstIndex { $0.id == id } }
                ?? rest.lastIndex { $0.folder == folder }.map { $0 + 1 } ?? rest.count
            rest.insert(contentsOf: block, at: index)
            objects = rest
            order.removeAll { moving.contains($0) }
        }
        tidy(&objects, &folders, &order)
    }

    /// The item to go before, or the next one after it that isn't itself being moved (dropping just above something
    /// that's being dragged means just above whatever follows it).
    private static func resolve(_ item: UUID?, in list: [UUID], skipping moving: Set<UUID>) -> UUID? {
        guard let item, var index = list.firstIndex(of: item) else { return nil }
        while index < list.count, moving.contains(list[index]) { index += 1 }
        return index < list.count ? list[index] : nil
    }
}
