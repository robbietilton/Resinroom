import XCTest
import simd
@testable import ResinroomCore

/// Dense meshes are prepared on several cores. Each step has to give exactly what working through the mesh in order gives.
final class DenseMeshTests: XCTestCase {
    /// A closed wavy slab with enough triangles to be split up, in a scrambled order, sharing no vertices.
    private static let mesh: Mesh = {
        let w = 300, h = 220
        func z(_ x: Int, _ y: Int, _ top: Bool) -> Float {
            let a = Float(x) * 0.11, b = Float(y) * 0.17
            return top ? 9 + sin(a) : (x / 40 % 2 == 0 ? 1 : 2 + sin(a) * cos(b))
        }
        func p(_ x: Int, _ y: Int, _ top: Bool) -> SIMD3<Float> { SIMD3(Float(x) * 0.2 - 30, Float(y) * 0.2 - 22, z(x, y, top)) }
        var faces: [[SIMD3<Float>]] = []
        for y in 0..<h { for x in 0..<w {
            let a = p(x, y, false), b = p(x+1, y, false), c = p(x+1, y+1, false), d = p(x, y+1, false)
            faces += [[a, c, b], [a, d, c]]
            let e = p(x, y, true), f = p(x+1, y, true), g = p(x+1, y+1, true), i = p(x, y+1, true)
            faces += [[e, f, g], [e, g, i]]
        } }
        func wall(_ a: (Int, Int), _ b: (Int, Int)) {
            faces += [[p(a.0, a.1, false), p(b.0, b.1, false), p(b.0, b.1, true)], [p(a.0, a.1, false), p(b.0, b.1, true), p(a.0, a.1, true)]]
        }
        for x in 0..<w { wall((x, 0), (x+1, 0)); wall((x+1, h), (x, h)) }
        for y in 0..<h { wall((w, y), (w, y+1)); wall((0, y+1), (0, y)) }
        var seed: UInt64 = 7
        for i in stride(from: faces.count - 1, to: 0, by: -1) where i % 3 != 0 {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            faces.swapAt(i, Int(seed >> 33) % (i + 1))
        }
        return try! Mesh(positions: faces.flatMap { $0 }, indices: (0..<UInt32(faces.count * 3)).map { $0 })
    }()
    private func part(_ rotation: SIMD3<Float> = [12, 7, 3]) -> SceneObject {
        var part = SceneObject(name: "Dense", mesh: Self.mesh)
        part.transform.rotation = rotation; part.dropToPlate(); return part
    }

    func testTopologyMatchesWalkingTheMeshInOrder() throws {
        let object = part([0, 0, 0]), other = part(), parts = [object, other]
        let triangles = SupportGeometry.Triangles(parts)
        XCTAssertGreaterThan(triangles.count, 500_000)
        let welded = try SupportGeometry.weldedCorners(parts, isCancelled: { false })
        var numbers: [SIMD3<Int64>: Int32] = [:], ids: [Int32] = []
        for t in triangles { for p in [t.0, t.1, t.2] {
            let key = SupportGeometry.weldKey(p)
            if numbers[key] == nil { numbers[key] = Int32(numbers.count) }
            ids.append(numbers[key]!)
        } }
        XCTAssertTrue(welded.ids == ids); XCTAssertEqual(welded.vertexCount, numbers.count)

        var parent = Array(triangles.indices), first = [Int](repeating: -1, count: numbers.count)
        func root(_ i: Int) -> Int { var i = i; while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }; return i }
        for (i, t) in triangles.enumerated() where simd_cross(t.1 - t.0, t.2 - t.0).z < -1e-12 {
            for c in 3*i..<3*i+3 {
                let v = Int(ids[c])
                if first[v] >= 0 { let x = root(i), y = root(first[v]); parent[max(x, y)] = min(x, y) } else { first[v] = i }
            }
        }
        XCTAssertTrue(try AdaptiveSupportPlanner.downwardPatches(triangles, welded: welded, isCancelled: { false }) == triangles.indices.map { Int32(root($0)) })

        var point = [SIMD3<Double>](repeating: .zero, count: numbers.count), lowest = [Bool](repeating: true, count: numbers.count)
        for (n, t) in triangles.enumerated() {
            let c = [t.0, t.1, t.2]
            for k in 0..<3 {
                let v = Int(ids[3*n+k]); point[v] = c[k]
                if c.contains(where: { $0.z < c[k].z - 1e-6 }) { lowest[v] = false }
            }
        }
        let expected = lowest.indices.filter { lowest[$0] }.map { point[$0] }.sorted { ($0.z, $0.x, $0.y) < ($1.z, $1.x, $1.y) }
        let minima = SupportGeometry.localMinima(triangles, welded: welded, minimumEdgeLength: 0.1)
        XCTAssertTrue(minima.points == expected); XCTAssertGreaterThan(minima.edges.count, 100)
        for (v, place) in minima.index.enumerated() { if (place >= 0) != lowest[v] { return XCTFail("Vertex \(v)") } }
    }

    func testCutsKeepTheirTrianglesAndOrder() throws {
        let object = part(), slicer = try MeshSlicer(objects: [object]), m = object.transform.matrix
        let world = Self.mesh.positions.map { p -> SIMD3<Double> in let w = m * SIMD4(p, 1); return SIMD3(Double(w.x), Double(w.y), Double(w.z)) }
        let heights = stride(from: 0, to: world.count, by: 3).map { min(world[$0].z, world[$0+1].z, world[$0+2].z) }
        let order = heights.indices.sorted { heights[$0] < heights[$1] || (heights[$0] == heights[$1] && $0 < $1) }
        XCTAssertEqual(slicer.height, world.map(\.z).max())
        for z in [0.05, 3.3, 7.125, slicer.height - 0.02] {
            // The scrambled mesh is sorted one way here and another there: the cut has to list the same triangles alike.
            var expected: [(SIMD2<Double>, SIMD2<Double>)] = []
            for n in order where heights[n] <= z {
                let t = Array(world[3*n..<3*n+3])
                guard t.map(\.z).max()! > z else { continue }
                let hits = [(0, 1), (1, 2), (2, 0)].compactMap { a, b -> SIMD2<Double>? in
                    guard (t[a].z <= z) != (t[b].z <= z) else { return nil }
                    let (low, high) = t[a].z < t[b].z ? (t[a], t[b]) : (t[b], t[a])
                    let hit = low + (high - low) * ((z - low.z) / (high.z - low.z)); return SIMD2(hit.x, hit.y)
                }
                if simd_length_squared(hits[1] - hits[0]) > 1e-18 { expected.append((hits[0], hits[1])) }
            }
            let cut = slicer.segments(at: z)
            XCTAssertEqual(cut.count, expected.count)
            XCTAssertTrue(zip(cut, expected).allSatisfy { ($0.p == $1.0 && $0.q == $1.1) || ($0.p == $1.1 && $0.q == $1.0) })
        }
    }

    func testRaysAndBoundsMatchTestingEverything() throws {
        let object = part(), m = object.transform.matrix, mesh = Self.mesh
        let triangles = SupportGeometry.Triangles([object]), world = SupportGeometry(triangles: triangles, optimizeRays: true)
        let points = mesh.positions.map { p -> SIMD3<Float> in let w = m * SIMD4(p, 1); return SIMD3(w.x, w.y, w.z) }
        let b = object.worldBounds
        XCTAssertEqual(b.minimum, points.reduce(points[0], simd_min)); XCTAssertEqual(b.maximum, points.reduce(points[0], simd_max))
        for k in 0..<12 {
            let x = Double(k) * 3.7 - 20, y = Double(k * 5 % 12) * 2.9 - 15, z = Double(k)
            var best: (z: Double, up: Bool)?
            for t in triangles {
                guard let hit = SupportGeometry.height(of: t, x: x, y: y), hit > z, hit < best?.z ?? .infinity else { continue }
                best = (hit, simd_cross(t.1 - t.0, t.2 - t.0).z > 0)
            }
            let found = world.lowestSurface(aboveX: x, y: y, z: z)
            XCTAssertEqual(found?.z, best?.z); XCTAssertEqual(found?.facesUp, best?.up)
            let origin = SIMD3<Float>(Float(x), Float(y), 80), direction = simd_normalize(SIMD3<Float>(0.1, Float(k) * 0.02, -1))
            let inverse = m.inverse, o4 = inverse * SIMD4(origin, 1), d4 = inverse * SIMD4(direction, 0)
            let o = SIMD3(o4.x, o4.y, o4.z), d = SIMD3(d4.x, d4.y, d4.z)
            var nearest = Float.infinity
            for i in stride(from: 0, to: mesh.indices.count, by: 3) {
                let a = mesh.positions[i], e1 = mesh.positions[i+1] - a, e2 = mesh.positions[i+2] - a, h = simd_cross(d, e2), det = simd_dot(e1, h)
                if abs(det) < 1e-10 { continue }
                let f = 1 / det, s = o - a, u = f * simd_dot(s, h), q = simd_cross(s, e1), v = f * simd_dot(d, q), t = f * simd_dot(e2, q)
                if u >= 0, u <= 1, v >= 0, u + v <= 1, t > 0 { nearest = min(nearest, t) }
            }
            XCTAssertEqual(try SupportEditing.surface(objects: [object], origin: origin, direction: direction)?.distance ?? .infinity, nearest)
        }
    }

    func testBatchedLayerChecksMatchOneAtATime() throws {
        // Slivers grazing the grid start as specks too faint to count; the layer over them depends on that.
        let block = Mesh.calibrationBlock()
        func bar(_ size: SIMD3<Float>, _ at: SIMD3<Float>) throws -> SceneObject {
            var part = SceneObject(name: "Bar", mesh: try Mesh(positions: block.positions.map { SIMD3($0.x*size.x/30, $0.y*size.y/20, $0.z*size.z/40) }, indices: block.indices))
            part.transform.position = at; return part
        }
        var parts = [try bar([20, 12, 3], .zero)]
        for k in 0..<6 {
            parts.append(try bar([0.08, 0.08, 0.12], [Float(k) * 3 - 8, 9, 0.5 + Float(k) * 0.21]))
            parts.append(try bar([1, 1, 0.5], [Float(k) * 3 - 8, 9, 0.62 + Float(k) * 0.21]))
        }
        let plate = try PlateSlice(objects: parts, thickness: 0.05, supports: nil)
        var previous: LayerRaster?, floating: [UInt8]?, single: [IslandAnalysis] = [], specks = 0
        for i in 0..<plate.count {
            let layer = try plate.layer(i), encoded = plate.slicer.layer(i, thickness: 0.05, raster: plate.raster, antialias: true, lift: plate.lift)
            XCTAssertEqual(layer.pixels, try PW0.decode(encoded.image, width: plate.raster.width, height: plate.raster.height).pixels)
            single.append(try IslandAnalysis.inspect(layer, previous: previous, previousFloating: floating))
            previous = layer; floating = single[i].floating; specks += floating!.contains { $0 > 0 } ? 1 : 0
        }
        XCTAssertGreaterThan(specks, 0)
        XCTAssertGreaterThan(single.reduce(0) { $0 + $1.count }, 0)
        for size in [1, 7, 32] {
            var last: PlateSlice.CheckedLayer?, done = 0
            while done < plate.count {
                let batch = try plate.check(done..<min(done + size, plate.count), previous: last)
                for layer in batch {
                    XCTAssertEqual(layer.islands.count, single[done].count); XCTAssertEqual(layer.islands.mask, single[done].mask)
                    XCTAssertEqual(layer.islands.floating, single[done].floating); done += 1
                }
                last = batch.last
            }
        }
    }
}
