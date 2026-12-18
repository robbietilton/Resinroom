import Foundation
import simd

public enum ImportUnit: String, CaseIterable, Identifiable, Sendable {
    case millimeters = "Millimeters", centimeters = "Centimeters", meters = "Meters", inches = "Inches"
    public var id: String { rawValue }
    public var millimetersPerUnit: Float {
        switch self { case .millimeters: 1; case .centimeters: 10; case .meters: 1000; case .inches: 25.4 }
    }
}

public enum MeshImporter {
    public static let supportedExtensions = ["stl", "obj", "fbx", "step", "stp"]
    public static let maximumFileBytes = 256 * 1024 * 1024
    /// About 3.5 GB in use at 7 million (import, view, supports and slicing); 12 million keeps clear of what a Mac has.
    public static let maximumTriangles = 12_000_000
    static let tooManyTriangles = "This model has more than 12 million triangles. Reduce it in your modeling app (decimate or remesh), then import it again."
    /// Reports how far reading has got, 0 to 1, at most about a hundred times. STL, OBJ and FBX; STEP can't say.
    public typealias Progress = @Sendable (Double) -> Void
    /// Passes a fraction on only when it has moved by at least 1%, so a caller can show it without being flooded.
    struct ProgressStep {
        let report: Progress?
        var last = -1.0
        mutating func callAsFunction(_ fraction: Double) {
            guard let report, fraction - last >= 0.01 else { return }
            last = fraction; report(min(max(fraction, 0), 1))
        }
    }
    public static func load(url: URL, unit: ImportUnit, progress: Progress? = nil) throws -> Mesh {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= maximumFileBytes else { throw ModelError.invalid("This prototype imports files up to 256 MB.") }
        if ["fbx","step","stp"].contains(url.pathExtension.lowercased()) { return try NativeModelImporter.load(url: url, progress: progress) }
        return try load(data: Data(contentsOf: url), fileExtension: url.pathExtension, unit: unit, progress: progress)
    }
    public static func load(data: Data, fileExtension: String, unit: ImportUnit = .millimeters, progress: Progress? = nil) throws -> Mesh {
        guard data.count <= maximumFileBytes else { throw ModelError.invalid("This prototype imports files up to 256 MB.") }
        switch fileExtension.lowercased() {
        // Reading is nearly all the time; building the mesh after it takes the last tenth.
        case "stl": return try stl(data, unit.millimetersPerUnit, ProgressStep(report: progress))
        case "obj": return try obj(data, unit.millimetersPerUnit, ProgressStep(report: progress))
        case "fbx", "step", "stp":
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(fileExtension)
            try data.write(to: url, options: .atomic)
            defer { try? FileManager.default.removeItem(at: url) }
            return try NativeModelImporter.load(url: url)
        default: throw ModelError.invalid("Import an STL, OBJ, FBX, STEP, or STP model.")
        }
    }
    /// STL repeats all three corners per face. Most shared points recur nearby.
    /// A fixed-size lookup avoids a second mesh-sized hash table. A collision
    /// only stores an extra vertex: never merge distinct points or change winding.
    private struct STLCorners {
        var points: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        private var recent: [UInt32]

        init(faces: Int) {
            var slots = 256
            while slots < min(faces, 1 << 20) { slots *= 2 }
            recent = Array(repeating: UInt32.max, count: slots)
            points.reserveCapacity(faces / 2 + 2)
            indices.reserveCapacity(faces * 3)
        }

        mutating func append(_ p: SIMD3<Float>) {
            let hash = (p.x.bitPattern &* 73_856_093) ^ (p.y.bitPattern &* 19_349_663) ^ (p.z.bitPattern &* 83_492_791)
            let slot = Int(hash ^ (hash >> 16)) & (recent.count - 1)
            let last = recent[slot]
            if last != .max, points[Int(last)] == p {
                indices.append(last)
            } else {
                let index = UInt32(points.count)
                recent[slot] = index
                points.append(p)
                indices.append(index)
            }
        }
    }

    private static func stl(_ data: Data, _ scale: Float, _ progress: ProgressStep) throws -> Mesh {
        var progress = progress
        if data.count >= 84 {
            let count = data.withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 80, as: UInt32.self)) }
            if 84 + UInt64(count) * 50 == UInt64(data.count) {
                guard count > 0, count <= maximumTriangles else { throw ModelError.invalid(count > maximumTriangles ? tooManyTriangles : "Invalid STL triangle count.") }
                var corners = STLCorners(faces: Int(count))
                try data.withUnsafeBytes { bytes in
                    for i in 0..<Int(count) {
                        if i.isMultiple(of: 4096) { try Task.checkCancellation(); progress(Double(i)/Double(count)*0.9) }
                        for v in 0..<3 {
                            let offset = 84+i*50+12+v*12
                            func value(_ n: Int) -> Float {
                                Float(bitPattern: UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: offset+n, as: UInt32.self))) * scale
                            }
                            corners.append(SIMD3(value(0),value(4),value(8)))
                        }
                    }
                }
                return try Mesh(positions: corners.points, indices: corners.indices)
            }
        }
        guard let source = String(data: data, encoding: .utf8), source.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("solid") else {
            throw ModelError.invalid("The STL is truncated or has an invalid binary triangle count.")
        }
        var corners = STLCorners(faces: data.count / 200)
        var inFacet = false; var loop = false; var count = 0; var sawEnd = false
        let lines = source.split(whereSeparator: \.isNewline)
        for (lineNumber,line) in lines.enumerated() {
            if lineNumber.isMultiple(of: 4096) { try Task.checkCancellation(); progress(Double(lineNumber)/Double(lines.count)*0.9) }
            let t = line.split(whereSeparator: \.isWhitespace)
            guard let key = t.first else { continue }
            switch key {
            case "solid": guard !inFacet else { throw malformedSTL() }
            case "facet": guard !inFacet, t.count == 5, t[1] == "normal" else { throw malformedSTL() }; inFacet = true; count = 0
            case "outer": guard inFacet, !loop, count == 0, t.count == 2, t[1] == "loop" else { throw malformedSTL() }; loop = true
            case "vertex":
                guard inFacet, loop, count < 3, t.count == 4, let x = Float(t[1]), let y = Float(t[2]), let z = Float(t[3]) else { throw malformedSTL() }
                corners.append(SIMD3(x,y,z)*scale); count += 1
                guard corners.indices.count <= maximumTriangles*3 else { throw ModelError.invalid(tooManyTriangles) }
            case "endloop": guard loop, count == 3 else { throw malformedSTL() }; loop = false
            case "endfacet": guard inFacet, !loop, count == 3 else { throw malformedSTL() }; inFacet = false
            case "endsolid": guard !inFacet else { throw malformedSTL() }; sawEnd = true
            default: throw malformedSTL()
            }
        }
        guard sawEnd, !inFacet, !corners.indices.isEmpty else { throw malformedSTL() }
        return try Mesh(positions: corners.points, indices: corners.indices)
    }
    private static func malformedSTL() -> ModelError { .invalid("The ASCII STL has malformed or incomplete facets.") }

    /// Reads OBJ bytes directly (no String or per-line splitting), which on a multi-million-triangle file is several
    /// times faster. Numbers parse exactly as before, with the same parser, whole tokens only.
    private static func obj(_ data: Data, _ scale: Float, _ progress: ProgressStep) throws -> Mesh {
        var progress = progress
        guard String(data: data, encoding: .utf8) != nil else { throw ModelError.invalid("OBJ must contain UTF-8 text.") }
        var points: [SIMD3<Float>] = []; var indices: [UInt32] = []
        let bytes = [UInt8](data)
        try bytes.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            let count = buffer.count
            var i = 0, lineNumber = 0
            func isSpace(_ b: UInt8) -> Bool { b == 32 || b == 9 || b == 11 || b == 12 || b == 13 }
            func isBreak(_ b: UInt8) -> Bool { b == 10 || b == 13 }
            while i < count {
                if lineNumber.isMultiple(of: 4096) { try Task.checkCancellation(); progress(Double(i)/Double(count)*0.9) }
                // One line: [lineStart, lineEnd), with a comment cut off.
                let lineStart = i
                while i < count && !isBreak(base[i]) { i += 1 }
                var lineEnd = i
                while i < count && isBreak(base[i]) { if base[i] == 10 { lineNumber += 1 }; i += 1 }
                if let hash = (lineStart..<lineEnd).first(where: { base[$0] == 35 }) { lineEnd = hash }
                // Tokens of the line.
                var tokens: [Range<Int>] = []
                var j = lineStart
                while j < lineEnd {
                    while j < lineEnd && isSpace(base[j]) { j += 1 }
                    let tokenStart = j
                    while j < lineEnd && !isSpace(base[j]) { j += 1 }
                    if j > tokenStart { tokens.append(tokenStart..<j) }
                    if tokens.count > 258 { break }
                }
                guard let key = tokens.first else { continue }
                func keyIs(_ text: String) -> Bool { key.count == text.utf8.count && zip(key, text.utf8).allSatisfy { base[$0] == $1 } }
                // The same parser as before (Swift's, correctly rounded), on just the token's bytes.
                func float(_ token: Range<Int>) -> Float? {
                    Float(String(decoding: UnsafeBufferPointer(start: base + token.lowerBound, count: token.count), as: UTF8.self))
                }
                if keyIs("v") {
                    guard tokens.count >= 4, let x = float(tokens[1]), let y = float(tokens[2]), let z = float(tokens[3]),
                          x.isFinite, y.isFinite, z.isFinite else {
                        throw ModelError.invalid("Invalid OBJ vertex on line \(lineNumber+1).")
                    }
                    var w: Float = 1
                    if tokens.count == 5 {
                        guard let value = float(tokens[4]), value.isFinite, abs(value) > 1e-12 else { throw ModelError.invalid("Invalid OBJ homogeneous coordinate.") }
                        w = value
                    }
                    points.append(SIMD3(x,y,z)*(scale/w))
                    guard points.count <= maximumTriangles*3 else { throw ModelError.invalid(tooManyTriangles) }
                } else if keyIs("f") {
                    guard tokens.count >= 4, tokens.count <= 257 else { throw ModelError.invalid("OBJ faces need 3–256 vertices.") }
                    var polygon: [Int] = []; polygon.reserveCapacity(tokens.count - 1)
                    for token in tokens.dropFirst() {
                        // The vertex number before any "/": an optional sign, then digits.
                        var k = token.lowerBound, negative = false, digits = 0, value = 0
                        if base[k] == 45 || base[k] == 43 { negative = base[k] == 45; k += 1 }
                        while k < token.upperBound, base[k] != 47 {
                            let d = Int(base[k]) - 48
                            guard d >= 0, d <= 9, value <= Int.max / 10 - 9 else { throw ModelError.invalid("Invalid OBJ face index.") }
                            value = value * 10 + d; digits += 1; k += 1
                        }
                        let index = negative ? -value : value
                        guard digits > 0, index != 0 else { throw ModelError.invalid("Invalid OBJ face index.") }
                        let resolved = index > 0 ? index-1 : points.count+index
                        guard resolved >= 0, resolved < points.count else { throw ModelError.invalid("OBJ face references a missing vertex.") }
                        polygon.append(resolved)
                    }
                    indices += try triangulate(polygon, points).map(UInt32.init)
                    guard indices.count/3 <= maximumTriangles else { throw ModelError.invalid(tooManyTriangles) }
                } else if keyIs("l") || keyIs("p") || keyIs("curv") || keyIs("surf") {
                    throw ModelError.invalid("OBJ curves, points, and surfaces are not printable meshes. Export polygon geometry.")
                }
            }
        }
        return try Mesh(positions: points, indices: indices)
    }

    // Ear clipping handles concave planar faces; triangle fans silently fill concavities.
    private static func triangulate(_ face: [Int], _ positions: [SIMD3<Float>]) throws -> [Int] {
        if face.count == 3 { return face }
        var n = SIMD3<Float>.zero
        for i in face.indices { n += simd_cross(positions[face[i]], positions[face[(i+1)%face.count]]) }
        guard simd_length(n) > 1e-8 else { throw ModelError.invalid("OBJ contains a degenerate polygon.") }
        let normal = simd_normalize(n), origin = positions[face[0]]
        let extent = max(Bounds(points: face.map { positions[$0] }).size.maxComponent,1)
        if !face.allSatisfy({ abs(simd_dot(positions[$0]-origin,normal)) <= extent*1e-4 }) {
            // A bent face (common with quads from modelling apps). A quad splits along its shorter diagonal, as those apps
            // do; a larger one is ear-clipped in its average plane, which is fine for the gentle bends exporters produce.
            if face.count == 4 {
                let d02 = simd_distance_squared(positions[face[0]], positions[face[2]])
                let d13 = simd_distance_squared(positions[face[1]], positions[face[3]])
                return d02 <= d13 ? [face[0],face[1],face[2], face[0],face[2],face[3]]
                                  : [face[0],face[1],face[3], face[1],face[2],face[3]]
            }
        }
        let axis = abs(n.x) > abs(n.y) ? (abs(n.x) > abs(n.z) ? 0 : 2) : (abs(n.y) > abs(n.z) ? 1 : 2)
        func project(_ p: SIMD3<Float>) -> SIMD2<Float> {
            switch axis { case 0: SIMD2(p.y,p.z); case 1: SIMD2(p.z,p.x); default: SIMD2(p.x,p.y) }
        }
        let p = face.map { project(positions[$0]) }
        func cross(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { a.x*b.y-a.y*b.x }
        let area = p.indices.reduce(Float(0)) { $0+cross(p[$1],p[($1+1)%p.count]) }
        let sign: Float = area >= 0 ? 1 : -1, epsilon: Float = extent*extent*1e-8
        var remaining = Array(face.indices); var output: [Int] = []
        while remaining.count > 3 {
            var clipped = false
            for i in remaining.indices {
                let a = remaining[(i+remaining.count-1)%remaining.count], b = remaining[i], c = remaining[(i+1)%remaining.count]
                guard sign*cross(p[b]-p[a],p[c]-p[b]) > epsilon else { continue }
                let occupied = remaining.contains { k in
                    guard k != a && k != b && k != c else { return false }
                    return sign*cross(p[b]-p[a],p[k]-p[a]) >= -epsilon && sign*cross(p[c]-p[b],p[k]-p[b]) >= -epsilon && sign*cross(p[a]-p[c],p[k]-p[c]) >= -epsilon
                }
                if !occupied { output += [face[a],face[b],face[c]]; remaining.remove(at: i); clipped = true; break }
            }
            guard clipped else { throw ModelError.invalid("OBJ polygon cannot be triangulated. Check overlapping edges or duplicate vertices.") }
        }
        return output+remaining.map { face[$0] }
    }
}
