import Foundation
import simd

public struct Bounds: Sendable, Equatable {
    public var minimum: SIMD3<Float>
    public var maximum: SIMD3<Float>
    public var size: SIMD3<Float> { maximum - minimum }
    public var center: SIMD3<Float> { (minimum + maximum) * 0.5 }
    public init(points: [SIMD3<Float>]) {
        minimum = points.first ?? .zero; maximum = minimum
        if points.count >= 262_144 {
            let pieces = Parallel.pieces(count: points.count)
            let found = (try? Parallel.map(count: pieces.count) { Bounds(points: points[pieces[$0]]) }) ?? []
            for b in found { minimum = simd_min(minimum, b.minimum); maximum = simd_max(maximum, b.maximum) }
            return
        }
        for p in points { minimum = simd_min(minimum, p); maximum = simd_max(maximum, p) }
    }
    private init(points: ArraySlice<SIMD3<Float>>) {
        minimum = points.first ?? .zero; maximum = minimum
        for p in points { minimum = simd_min(minimum, p); maximum = simd_max(maximum, p) }
    }
}

/// Value copies of a mesh share each lazily built index. The last copy releases
/// its storage, including when a project closes. Each index has its own lock so
/// background welding cannot block a bounds lookup on the main thread.
final class MeshIndex<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value?

    func get(_ build: () throws -> Value) rethrows -> Value {
        lock.lock(); defer { lock.unlock() }
        if let value { return value }
        let result = try build()
        value = result
        return result
    }
}

public struct Mesh: Codable, Sendable, Identifiable {
    // A project can be reloaded with the same saved IDs but different geometry.
    let geometryID = UUID()
    let volumeIndex = MeshIndex<Double>()
    let lowestIndex = MeshIndex<LowestPointIndex>()
    let rayIndex = MeshIndex<MeshRayIndex>()
    let weldIndex = MeshIndex<SupportGeometry.WeldedCorners>()
    public let id: UUID
    public let positions: [SIMD3<Float>]
    public let indices: [UInt32]
    public var triangleCount: Int { indices.count / 3 }
    public let bounds: Bounds

    public init(positions: [SIMD3<Float>], indices: [UInt32], id: UUID = UUID()) throws {
        guard !positions.isEmpty, !indices.isEmpty, indices.count.isMultiple(of: 3),
              Self.all(positions.count, { let p = positions[$0]; return p.x.isFinite && p.y.isFinite && p.z.isFinite && simd_reduce_max(abs(p)) < 1_000_000 }),
              Self.all(indices.count, { Int(indices[$0]) < positions.count }) else {
            throw ModelError.invalid("The mesh has missing, invalid, or out-of-range geometry.")
        }
        guard Self.all(indices.count / 3, { t in
            let a = Int(indices[3*t]), b = Int(indices[3*t+1]), c = Int(indices[3*t+2])
            return simd_length_squared(simd_cross(positions[b] - positions[a], positions[c] - positions[a])) > 1e-16
        }) else {
            throw ModelError.invalid("The mesh contains zero-area triangles. Repair the source mesh before importing.")
        }
        self.id = id; self.positions = positions; self.indices = indices; self.bounds = Bounds(points: positions)
    }

    /// Whether every one of `count` items passes, checked on several cores for a dense mesh.
    private static func all(_ count: Int, _ passes: @Sendable (Int) -> Bool) -> Bool {
        let pieces = Parallel.pieces(count: count)
        return ((try? Parallel.map(count: pieces.count) { pieces[$0].allSatisfy(passes) }) ?? [false]).allSatisfy { $0 }
    }
    /// Studio lighting uses face derivatives. Only compute smooth normals for callers that need them.
    public var normals: [SIMD3<Float>] {
        var normals = Array(repeating: SIMD3<Float>.zero, count: positions.count)
        for i in stride(from: 0, to: indices.count, by: 3) {
            let a = Int(indices[i]), b = Int(indices[i+1]), c = Int(indices[i+2])
            let n = simd_cross(positions[b] - positions[a], positions[c] - positions[a])
            normals[a] += n; normals[b] += n; normals[c] += n
        }
        return normals.map { simd_length_squared($0) > 1e-16 ? simd_normalize($0) : SIMD3(0,0,1) }
    }
    // Format 2 stores geometry as little-endian binary (base64 in JSON); format 1 used number arrays.
    enum CodingKeys: String, CodingKey { case id, positions, indices, positionData, indexData }
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = try c.decode(UUID.self, forKey: .id)
        if let positionData = try c.decodeIfPresent(Data.self, forKey: .positionData) {
            let indexData = try c.decode(Data.self, forKey: .indexData)
            guard positionData.count % 12 == 0, indexData.count % 4 == 0 else {
                throw ModelError.invalid("The project's mesh data is truncated.")
            }
            let words = Self.littleEndian(positionData, as: UInt32.self)
            let positions: [SIMD3<Float>] = Parallel.array(count: words.count / 3) { range, out in
                for i in range { out[i] = SIMD3(Float(bitPattern: words[3*i]), Float(bitPattern: words[3*i+1]), Float(bitPattern: words[3*i+2])) }
            }
            try self.init(positions: positions, indices: Self.littleEndian(indexData, as: UInt32.self), id: id)
        } else {
            try self.init(positions: c.decode([SIMD3<Float>].self, forKey: .positions),
                          indices: c.decode([UInt32].self, forKey: .indices), id: id)
        }
    }
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        var floats = [UInt32](); floats.reserveCapacity(positions.count * 3)
        for p in positions { floats += [p.x.bitPattern.littleEndian, p.y.bitPattern.littleEndian, p.z.bitPattern.littleEndian] }
        try c.encode(floats.withUnsafeBytes { Data($0) }, forKey: .positionData)
        try c.encode(indices.map(\.littleEndian).withUnsafeBytes { Data($0) }, forKey: .indexData)
    }
    static func littleEndian<T: FixedWidthInteger>(_ data: Data, as: T.Type) -> [T] {
        var values = [T](repeating: 0, count: data.count / MemoryLayout<T>.size)
        _ = values.withUnsafeMutableBytes { data.copyBytes(to: $0) }
        return values.map { T(littleEndian: $0) }
    }
    public static func calibrationBlock() -> Mesh {
        let p: [SIMD3<Float>] = [SIMD3(-15,-10,0), SIMD3(15,-10,0), SIMD3(15,10,0), SIMD3(-15,10,0),
                                SIMD3(-15,-10,40), SIMD3(15,-10,40), SIMD3(15,10,40), SIMD3(-15,10,40)]
        let faces = [[0,3,2,1], [4,5,6,7], [0,1,5,4], [1,2,6,5], [2,3,7,6], [3,0,4,7]]
        var vertices: [SIMD3<Float>] = []; var indices: [UInt32] = []
        for f in faces {
            let start = UInt32(vertices.count); vertices += f.map { p[$0] }
            indices += [start,start+1,start+2,start,start+2,start+3]
        }
        return try! Mesh(positions: vertices, indices: indices)
    }
}

public struct Transform: Codable, Sendable, Equatable {
    public var position: SIMD3<Float> = .zero
    public var rotation: SIMD3<Float> = .zero
    public var scale: Float = 1
    // Optional for backward-compatible project decoding. Keeps world-axis stretching exact,
    // including rotated selections, without baking or repeatedly resampling mesh vertices.
    private var deformation: LinearDeformation?
    private struct LinearDeformation: Codable, Sendable, Equatable {
        var x: SIMD3<Float>; var y: SIMD3<Float>; var z: SIMD3<Float>
        var matrix: simd_float3x3 { simd_float3x3(columns: (x,y,z)) }
        init(_ m: simd_float3x3) { x = m.columns.0; y = m.columns.1; z = m.columns.2 }
    }
    public init() {}
    public var isValid: Bool {
        [position.x,position.y,position.z,rotation.x,rotation.y,rotation.z,scale].allSatisfy(\.isFinite)
            && deformationIsValid
            && scale >= 0.0001 && scale <= 10_000 && simd_reduce_max(abs(position)) < 1_000_000
    }
    public var matrix: simd_float4x4 {
        let r = rotation * (.pi / 180)
        let qx = simd_quatf(angle: r.x, axis: SIMD3(1,0,0)), qy = simd_quatf(angle: r.y, axis: SIMD3(0,1,0)), qz = simd_quatf(angle: r.z, axis: SIMD3(0,0,1))
        var result = simd_float4x4(qz * qy * qx)
        if let deformation {
            let linear = simd_float3x3(orientation) * deformation.matrix
            result.columns.0 = SIMD4(linear.columns.0,0)
            result.columns.1 = SIMD4(linear.columns.1,0)
            result.columns.2 = SIMD4(linear.columns.2,0)
        }
        result.columns.0 *= scale; result.columns.1 *= scale; result.columns.2 *= scale
        result.columns.3 = SIMD4(position, 1)
        return result
    }
    /// Stretch along the fixed world axes, including uniform scale and retained deformation.
    /// World-axis scaling multiplies the corresponding row norm without changing the other two.
    public var worldAxisScale: SIMD3<Float> {
        let m = matrix
        return SIMD3(simd_length(SIMD3(m.columns.0.x,m.columns.1.x,m.columns.2.x)),
                     simd_length(SIMD3(m.columns.0.y,m.columns.1.y,m.columns.2.y)),
                     simd_length(SIMD3(m.columns.0.z,m.columns.1.z,m.columns.2.z)))
    }
    public var orientation: simd_quatf {
        let r = rotation * (.pi / 180)
        return simd_quatf(angle: r.z, axis: SIMD3(0,0,1)) * simd_quatf(angle: r.y, axis: SIMD3(0,1,0)) * simd_quatf(angle: r.x, axis: SIMD3(1,0,0))
    }
    /// Applies a world-space rotation, keeping `pivot` fixed in world space.
    public func rotated(by delta: simd_quatf, about pivot: SIMD3<Float>) -> Transform {
        var result = self
        result.position = pivot + delta.act(position - pivot)
        result.rotation = Transform.eulerDegrees(delta * orientation)
        return result
    }
    /// Applies a uniform scale factor, keeping `pivot` fixed in world space.
    public func scaled(by factor: Float, about pivot: SIMD3<Float>) -> Transform {
        var result = self
        result.scale = scale * factor
        result.position = pivot + (position - pivot) * factor
        return result
    }
    /// Restore imported size/shape, including nonuniform world-axis stretching.
    public func resettingScale() -> Transform {
        var result = self; result.scale = 1; result.deformation = nil; return result
    }
    private var deformationIsValid: Bool {
        guard let m = deformation?.matrix else { return true }
        let columns = [m.columns.0,m.columns.1,m.columns.2]
        guard columns.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite && simd_length($0)*scale <= 10_000 }),
              simd_determinant(m) > 0 else { return false }
        let inverse = m.inverse
        return [inverse.columns.0,inverse.columns.1,inverse.columns.2].allSatisfy { simd_length($0)/scale <= 10_000 }
    }
    /// Exact world-axis scale about a shared pivot. A rotated object may acquire shear;
    /// retaining the full linear map preserves the intended geometry and group spacing.
    public func scaled(by factors: SIMD3<Float>, about pivot: SIMD3<Float>) -> Transform {
        scaled(by: factors, along: matrix_identity_float3x3, about: pivot)
    }
    /// Stretch along a frame's axes (its columns, orthonormal) about a shared pivot. Along the part's own axes
    /// (Local) a turned part keeps its shape; along the plate's (identity) it may shear, as above.
    public func scaled(by factors: SIMD3<Float>, along frame: simd_float3x3, about pivot: SIMD3<Float>) -> Transform {
        var result = self
        let r = simd_float3x3(orientation)
        let stretch = frame * simd_float3x3(diagonal: factors) * frame.transpose
        result.deformation = LinearDeformation(r.transpose * stretch * r * (deformation?.matrix ?? matrix_identity_float3x3))
        result.position = pivot + stretch * (position-pivot)
        return result
    }
    /// Euler angles (degrees) for the Z·Y·X convention used by `matrix`.
    public static func eulerDegrees(_ q: simd_quatf) -> SIMD3<Float> {
        let m = simd_float3x3(q.normalized)
        let sy = Swift.max(-1, Swift.min(1, -m.columns.0.z))
        let y = asin(sy), x: Float, z: Float
        if abs(sy) < 0.99999 {
            x = atan2(m.columns.1.z, m.columns.2.z); z = atan2(m.columns.0.y, m.columns.0.x)
        } else {
            x = 0; z = atan2(-m.columns.1.x, m.columns.1.y)
        }
        return SIMD3(x, y, z) * (180 / .pi)
    }
}

/// Shared by value copies, but keyed by the complete transform. Excluded from saved files.
/// A part's world bounds for its last few transforms. Several, because copies of a part share this cache and are often
/// asked at once at slightly different places (the part and its lifted, as-printed copy); one entry would keep
/// evicting the other and re-measuring every frame. Measured through the mesh's LowestPointIndex: exact, and fast.
private final class SceneBoundsCache: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [(Transform,Bounds)] = []
    func bounds(mesh:Mesh,transform:Transform) -> Bounds {
        lock.lock()
        if let hit = entries.firstIndex(where: { $0.0 == transform }) {
            let found = entries[hit].1
            if hit > 0 { entries.insert(entries.remove(at: hit), at: 0) }
            lock.unlock(); return found
        }
        lock.unlock()
        let (low, high) = LowestPointIndex.for(mesh).bounds(transform.matrix)
        var result = mesh.bounds; result.minimum = low; result.maximum = high
        lock.lock(); entries.insert((transform,result), at: 0); if entries.count > 4 { entries.removeLast() }; lock.unlock()
        return result
    }
}

public struct SceneObject: Codable, Sendable, Identifiable {
    public var id = UUID()
    public var name: String
    public fileprivate(set) var mesh: Mesh
    public var transform: Transform
    /// Whether it's shown, printed and supported: its own eye and its folder's eye both on. Setting it sets the part's
    /// own eye; a hidden folder hides the part without changing that, so showing the folder again brings back exactly
    /// the parts that were showing.
    public var isVisible: Bool {
        get { ownVisible && !hiddenByFolder }
        set { ownVisible = newValue }
    }
    /// The part's own eye (saved as "isVisible").
    public var ownVisible = true
    /// Its folder is hidden. Kept up to date by `ObjectList.tidy`; never saved.
    public var hiddenByFolder = false
    /// This object's own support settings. The app gives every object a value; nil is for core callers
    /// that pass shared settings instead.
    public var supports: ObjectSupports?
    public var adjustments = PartAdjustments()
    /// The objects-list folder it's in (see `ObjectFolder`), if any.
    public var folder: UUID?
    /// The calculated inner shell and the wall it was made for. Worked out again as needed, never saved.
    public var resolvedShell: ResolvedShell?
    public struct ResolvedShell: Sendable {
        public var wall: Float, mesh: Mesh?
        public init(wall: Float, mesh: Mesh?) { self.wall = wall; self.mesh = mesh }
    }
    private var boundsCache = SceneBoundsCache()
    public init(name: String, mesh: Mesh, transform: Transform = Transform()) {
        self.name = name; self.mesh = mesh; self.transform = transform
    }
    enum CodingKeys: String, CodingKey { case id,name,mesh,transform,isVisible,supports,adjustments,folder }
    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id); try values.encode(name, forKey: .name); try values.encode(mesh, forKey: .mesh)
        try values.encode(transform, forKey: .transform); try values.encode(ownVisible, forKey: .isVisible)
        try values.encodeIfPresent(supports, forKey: .supports); try values.encode(adjustments, forKey: .adjustments)
        try values.encodeIfPresent(folder, forKey: .folder)
    }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy:CodingKeys.self)
        id = try values.decode(UUID.self,forKey:.id)
        name = try values.decode(String.self,forKey:.name)
        mesh = try values.decode(Mesh.self,forKey:.mesh)
        transform = try values.decode(Transform.self,forKey:.transform)
        ownVisible = try values.decodeIfPresent(Bool.self,forKey:.isVisible) ?? true
        supports = try values.decodeIfPresent(ObjectSupports.self,forKey:.supports)
        adjustments = try values.decodeIfPresent(PartAdjustments.self,forKey:.adjustments) ?? .init()
        folder = try values.decodeIfPresent(UUID.self,forKey:.folder)
    }
    public var worldBounds: Bounds {
        boundsCache.bounds(mesh:mesh,transform:transform)
    }
    /// Its own size along the imported file's axes: scale and stretch count, rotation doesn't, so turning the part
    /// leaves it unchanged. (Fit on the plate uses `worldBounds`, which does turn with it.)
    public var unrotatedSize: SIMD3<Float> {
        var still = transform; still.rotation = .zero; still.position = .zero
        return boundsCache.bounds(mesh:mesh,transform:still).size
    }
    /// The centre of the part's own bounding box (in its imported frame), where it is now. It turns and moves with the
    /// part, so turning about it always turns about the same spot on the part.
    public var ownCenter: SIMD3<Float> {
        let c = transform.matrix * SIMD4(mesh.bounds.center, 1)
        return SIMD3(c.x, c.y, c.z)
    }
    /// What the transform gizmo turns and resizes about: the average of the parts' own centres. An average (not the
    /// middle of a box around them) stays put when they turn or resize about it together.
    public static func pivot(of objects: [SceneObject]) -> SIMD3<Float>? {
        guard !objects.isEmpty else { return nil }
        return objects.reduce(SIMD3<Float>.zero) { $0 + $1.ownCenter } / Float(objects.count)
    }
    /// Where the part is, as people see it: X and Y of its centre, and Z of its lowest point above the plate.
    /// The stored position is the imported mesh's origin, which can be anywhere relative to the part.
    public var placement: SIMD3<Float> {
        let b = worldBounds
        return SIMD3(b.center.x,b.center.y,b.minimum.z)
    }
    /// The transform that puts `placement` at this value.
    public func transform(placedAt target: SIMD3<Float>) -> Transform {
        var next = transform
        next.position += target-placement
        return next
    }
    /// The transform with these rotation angles, turning the part about its own centre.
    public func transform(rotatedTo rotation: SIMD3<Float>) -> Transform {
        var copy = self
        copy.transform.rotation = rotation
        copy.transform.position += worldBounds.center-copy.worldBounds.center
        return copy.transform
    }
    public mutating func centerOnPlate() {
        let b = worldBounds; transform.position -= SIMD3(b.center.x,b.center.y,b.minimum.z)
    }
    public mutating func dropToPlate() { transform.position.z -= worldBounds.minimum.z }
}

public enum BuildPlate {
    /// The height of a part's lowest point where it stands now: the same answer as checking every vertex, found
    /// through the mesh's LowestPointIndex so a turn or a resize can settle the part on every step.
    public static func lowestPoint(_ object: SceneObject) -> Float {
        LowestPointIndex.for(object.mesh).lowest(object.transform.matrix)
    }
    /// Builds a mesh's lowest-point index ahead of time (it takes a moment on a large mesh).
    public static func prepareLowestPoint(_ mesh: Mesh) { _ = LowestPointIndex.for(mesh); _ = MeshRayIndex.for(mesh) }
    /// The selected printer's build volume (mm), set when the printer changes. The Photon P1's until then (the app's
    /// own starting printer), so adding printers never changes it.
    public static var size: SIMD3<Float> { lock.lock(); defer { lock.unlock() }; return current }
    public static func use(_ size: SIMD3<Float>) { lock.lock(); current = size; lock.unlock() }
    nonisolated(unsafe) private static var current = (PrinterDefinition.named("Anycubic Photon P1") ?? PrinterDefinition.all.first)?.plate
        ?? SIMD3<Float>(200, 120, 200)
    private static let lock = NSLock()
    /// Raise an edited group only when it penetrates the plate. Use real mesh vertices rather than
    /// rotated bounding-box corners, and preserve relative positions and intentional positive height.
    @discardableResult
    public static func raiseToPlate(_ objects: inout [SceneObject], ids: Set<UUID>) -> Float {
        var lowest: Float = 0
        for object in objects where ids.contains(object.id) { lowest = min(lowest, lowestPoint(object)) }
        guard lowest < 0 else { return 0 }
        for i in objects.indices where ids.contains(objects[i].id) { objects[i].transform.position.z -= lowest }
        return -lowest
    }
    /// After a rotate or scale, each part that was resting on the plate goes back down to it, so turning a part can't
    /// leave it hovering. Moves never drop a part, and a part already lifted off the plate stays at its height.
    public static func settleOnPlate(_ objects: inout [SceneObject], before: [SceneObject], ids: Set<UUID>) {
        func lowest(_ object: SceneObject) -> Float { lowestPoint(object) }
        func linear(_ t: Transform) -> [SIMD4<Float>] { let m = t.matrix; return [m.columns.0, m.columns.1, m.columns.2] }
        let earlier = Dictionary(before.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for i in objects.indices where ids.contains(objects[i].id) {
            guard let old = earlier[objects[i].id], linear(old.transform) != linear(objects[i].transform),
                  lowest(old) <= 0.01 else { continue }
            let gap = lowest(objects[i])
            if gap > 0.001 { objects[i].transform.position.z -= gap } // A turn about Z leaves only rounding noise.
        }
    }
    public static func contains(_ b: Bounds) -> Bool {
        let e: Float = 0.001
        return b.minimum.x >= -size.x/2-e && b.maximum.x <= size.x/2+e
            && b.minimum.y >= -size.y/2-e && b.maximum.y <= size.y/2+e
            && b.minimum.z >= -e && b.maximum.z <= size.z+e
    }
}

public enum ModelError: LocalizedError {
    case invalid(String)
    public var errorDescription: String? { switch self { case .invalid(let message): message } }
}

public struct Project: Codable, Sendable {
    public let formatVersion: Int
    public var objects: [SceneObject]
    public var material: MaterialProfile?
    /// The objects list's folders. Which parts are in each is saved on the parts (`SceneObject.folder`).
    public var folders: [ObjectFolder]
    /// The list's top-level order: folders and parts in no folder (see `ObjectList`).
    public var order: [UUID]
    public var thumbnailPNG: Data?
    enum CodingKeys: String, CodingKey {
        case formatVersion, objects, material, folders, order
        case thumbnailPNG = "_thumbnailPNG"
    }
    public init(objects: [SceneObject], material: MaterialProfile? = nil, folders: [ObjectFolder] = [], order: [UUID] = [],
                thumbnailPNG: Data? = nil) {
        formatVersion = 4; self.objects = objects; self.material = material; self.folders = folders; self.order = order
        self.thumbnailPNG = thumbnailPNG
    }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = try values.decode(Int.self, forKey: .formatVersion)
        objects = try values.decode([SceneObject].self, forKey: .objects)
        material = try values.decodeIfPresent(MaterialProfile.self, forKey: .material)
        folders = try values.decodeIfPresent([ObjectFolder].self, forKey: .folders) ?? []
        order = try values.decodeIfPresent([UUID].self, forKey: .order) ?? []
        thumbnailPNG = try values.decodeIfPresent(Data.self, forKey: .thumbnailPNG)
    }
    public static func read(_ data: Data) throws -> Project {
        struct Header: Decodable { let formatVersion: Int }
        func supported(_ version: Int) throws {
            guard [1, 2, 3, 4].contains(version) else { throw ModelError.invalid("This project uses an unsupported format version.") }
        }
        // Reading only the version still parses the whole file, so that's left for when the project itself won't read: a
        // newer version's layout can differ, and the version is then what to report.
        var result: Project
        do { result = try JSONDecoder().decode(Project.self, from: data) } catch {
            try supported(try JSONDecoder().decode(Header.self, from: data).formatVersion)
            throw error
        }
        try supported(result.formatVersion)
        guard Set(result.folders.map(\.id)).count == result.folders.count else { throw ModelError.invalid("The project contains duplicate folder IDs.") }
        guard result.material?.isValid != false else { throw ModelError.invalid("The saved material profile has invalid values.") }
        guard Set(result.objects.map(\.id)).count == result.objects.count,
              result.objects.allSatisfy({ $0.transform.isValid && $0.supports?.settings.isValid != false }) else {
            throw ModelError.invalid("The project contains invalid transforms or duplicate object IDs.")
        }
        var meshes: [UUID: Mesh] = [:]
        for i in result.objects.indices {
            let mesh = result.objects[i].mesh
            if let other = meshes[mesh.id] {
                guard other.positions == mesh.positions, other.indices == mesh.indices else {
                    throw ModelError.invalid("The project contains conflicting geometry IDs.")
                }
                // Restore the shared mesh and indices that duplication uses in memory.
                result.objects[i].mesh = other
            } else {
                meshes[mesh.id] = mesh
            }
        }
        ObjectList.tidy(&result.objects, &result.folders, &result.order)
        return result
    }
    /// Always writes the current format, even for a project that was read from an older one.
    public func data() throws -> Data {
        let encoder = JSONEncoder()
        // A bounded reader in Finder can read the image without decoding large model arrays.
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(Project(objects: objects, material: material, folders: folders, order: order, thumbnailPNG: thumbnailPNG))
    }
}

extension SIMD3 where Scalar == Float {
    public var maxComponent: Float { Swift.max(x,Swift.max(y,z)) }
}

/// A mesh's points grouped into small clusters, each with a bounding box, so its lowest point under any transform
/// is found without visiting every vertex: a cluster whose box can't reach below the best point so far is skipped.
/// The answer is the same as checking every vertex. Built once per mesh, in linear time (a grid bucket sort).
final class LowestPointIndex: @unchecked Sendable {
    private struct Cluster { var low, high: SIMD3<Float>; var start: Int; var end: Int }
    private let points: [SIMD3<Float>]
    private let clusters: [Cluster]

    static func `for`(_ mesh: Mesh) -> LowestPointIndex {
        mesh.lowestIndex.get { LowestPointIndex(mesh) }
    }

    private init(_ mesh: Mesh) {
        let source = mesh.positions
        // Small meshes: one cluster, checked point by point.
        guard source.count > 2048 else {
            points = source; clusters = source.isEmpty ? [] : [Cluster(low: mesh.bounds.minimum, high: mesh.bounds.maximum, start: 0, end: source.count)]
            return
        }
        let low = mesh.bounds.minimum, size = simd_max(mesh.bounds.maximum - low, SIMD3(repeating: 1e-6))
        let side = max(1, Int(cbrt(Double(source.count) / 64)))
        @Sendable func cell(_ p: SIMD3<Float>) -> Int {
            let q = simd_clamp(SIMD3<Int>(((p - low) / size * Float(side)).rounded(.down)), SIMD3(repeating: 0), SIMD3(repeating: side - 1))
            return (q.z * side + q.y) * side + q.x
        }
        let cellCount = side * side * side
        let cells: [Int32] = Parallel.array(count: source.count) { range, out in for i in range { out[i] = Int32(cell(source[i])) } }
        var counts = [Int](repeating: 0, count: cellCount + 1)
        for c in cells { counts[Int(c) + 1] += 1 }
        for i in 1..<counts.count { counts[i] += counts[i - 1] }
        // Each worker places the points of its own run of cells.
        let starts = counts, pieces = Parallel.pieces(count: cellCount, minimum: 1024, limit: 8)
        let sorted = [SIMD3<Float>](unsafeUninitializedCapacity: source.count) { buffer, initialized in
            let out = Parallel.Shared(buffer.baseAddress!)
            Parallel.each(pieces.count) { piece in
                let first = Int32(pieces[piece].lowerBound), last = Int32(pieces[piece].upperBound)
                var next = Array(starts[pieces[piece]])
                cells.withUnsafeBufferPointer { cells in source.withUnsafeBufferPointer { source in
                    for i in cells.indices where cells[i] >= first && cells[i] < last {
                        let c = Int(cells[i] - first)
                        out.pointer[next[c]] = source[i]; next[c] += 1
                    }
                } }
            }
            initialized = source.count
        }
        let result = ((try? Parallel.map(count: pieces.count) { piece -> [Cluster] in
            var found: [Cluster] = []
            for c in pieces[piece] where starts[c + 1] > starts[c] {
                var lo = sorted[starts[c]], hi = lo
                for i in starts[c]..<starts[c + 1] { lo = simd_min(lo, sorted[i]); hi = simd_max(hi, sorted[i]) }
                found.append(Cluster(low: lo, high: hi, start: starts[c], end: starts[c + 1]))
            }
            return found
        }) ?? []).flatMap { $0 }
        points = sorted; clusters = result
    }

    /// The lowest world height of the mesh under `matrix`, exactly as `min((matrix * point).z)` over every point.
    func lowest(_ matrix: simd_float4x4) -> Float { clusters.isEmpty ? 0 : extreme(matrix, axis: 2, highest: false) }
    /// The mesh's world bounds under `matrix`, exactly as transforming every point.
    func bounds(_ matrix: simd_float4x4) -> (low: SIMD3<Float>, high: SIMD3<Float>) {
        guard !clusters.isEmpty else { return (SIMD3(repeating: .infinity), SIMD3(repeating: -.infinity)) }
        let low = SIMD3((0..<3).map { extreme(matrix, axis: $0, highest: false) })
        let high = SIMD3((0..<3).map { extreme(matrix, axis: $0, highest: true) })
        return (low, high)
    }
    /// The smallest (or largest) world coordinate on `axis` under `matrix`, over every point.
    private func extreme(_ matrix: simd_float4x4, axis: Int, highest: Bool) -> Float {
        let sign: Float = highest ? -1 : 1
        let row = SIMD3(matrix.columns.0[axis], matrix.columns.1[axis], matrix.columns.2[axis]) * sign
        // Select the box corner furthest along this signed direction. Use the
        // same matrix operation for corners and vertices so tied faces can be
        // skipped even on a large flat base or an axis-aligned wall.
        let negative = row .< 0
        func floor(_ c: Cluster) -> Float {
            let corner = c.low.replacing(with: c.high, where: negative)
            return (matrix * SIMD4(corner, 1))[axis] * sign
        }
        // Values are compared negated for the largest, so one search finds both.
        func scan(_ c: Cluster, _ best: Float) -> Float {
            var best = best
            for i in c.start..<c.end { best = min(best, (matrix * SIMD4(points[i], 1))[axis] * sign) }
            return best
        }
        if clusters.count == 1 { return scan(clusters[0], .infinity) * sign }
        var seed = clusters[0], bound = floor(seed)
        for c in clusters.dropFirst() {
            let value = floor(c)
            if value < bound { seed = c; bound = value }
        }
        var best = scan(seed, .infinity)
        if best > bound {
            for c in clusters where c.start != seed.start && floor(c) < best {
                best = scan(c, best)
                if best == bound { break }
            }
        }
        return best * sign
    }
}
