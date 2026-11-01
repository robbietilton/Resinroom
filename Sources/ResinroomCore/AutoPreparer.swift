import Foundation
import simd

/// Bounded, deterministic orientation suggestions followed by support-aware shelf layout.
/// Scores are geometric proxies, not a peel-force simulation or a print-success guarantee.
public enum AutoPreparer {
    public struct Result: Sendable {
        public let objects: [SceneObject]
        public let supports: SLASupports.Plan
    }
    private struct Sample {
        var normal: SIMD3<Float>
        var center: SIMD3<Float>
        var area: Float
    }
    private struct Candidate {
        var object: SceneObject
        var score: Float
        var size: SIMD3<Float>
    }
    public static func prepare(_ objects: [SceneObject], settings: SLASupports.Settings,
                               thickness: Double = 0.05,
                               isCancelled: @Sendable () -> Bool = { false },
                               progress: @Sendable (String) -> Void = { _ in }) throws -> Result {
        func check() throws { if isCancelled() || Task.isCancelled { throw CancellationError() } }
        try check()
        guard !objects.isEmpty, objects.count <= 512 else {
            throw ModelError.invalid("Auto-prepare needs between 1 and 512 parts.")
        }
        guard settings.isValid, thickness.isFinite, thickness > 0 else {
            throw ModelError.invalid("Fix the support settings and layer thickness before auto-preparing.")
        }
        let padRadius = Float(max(settings.pillarRadius+settings.padMargin,settings.spacing*0.75))
        let margin = 3+padRadius, spacing = 5+2*padRadius
        let lift = Float(settings.padThickness+settings.elevation)
        var choices: [[Candidate]] = []
        for (index,object) in objects.enumerated() {
            try check()
            progress("Finding orientations · \(index+1)/\(objects.count)")
            let candidates = try orientations(object,margin: margin,lift: lift,isCancelled: isCancelled)
            guard !candidates.isEmpty else {
                throw ModelError.invalid("\(object.name) has no fitting orientation with room for supports. Its size has not been changed.")
            }
            choices.append(candidates)
        }
        try check()
        progress("Arranging parts and support bases…")
        // Try score-first and compact layouts, plus alternate in-plane orientations.
        // Failure is conservative: shelf packing cannot prove that no nesting solution exists.
        var layouts: [(objects: [SceneObject],score: Float)] = []
        for strategy in 0..<6 {
            try check()
            let selected = choices.map { candidates -> Candidate in
                switch strategy {
                case 0: return candidates[0]
                case 1: return candidates.min { $0.size.x*$0.size.y < $1.size.x*$1.size.y }!
                case 2: return candidates.min { $0.size.y < $1.size.y }!
                case 3: return candidates.min { $0.size.x < $1.size.x }!
                default:
                    // Rank a different footprint balance without discarding geometric quality.
                    return candidates.min {
                        ($0.score + Float(strategy-3)*0.2*$0.size.y/BuildPlate.size.y) <
                        ($1.score + Float(strategy-3)*0.2*$1.size.y/BuildPlate.size.y)
                    }!
                }
            }
            do {
                let arranged = try PlateArranger.arrange(selected.map(\.object),spacing: spacing,margin: margin)
                layouts.append((arranged,selected.reduce(0) { $0+$1.score }))
            } catch is CancellationError { throw CancellationError() }
            catch { /* Try the next deterministic set of fitting orientations. */ }
        }
        guard let arranged = layouts.min(by: { $0.score < $1.score })?.objects else {
            throw ModelError.invalid("Auto-prepare could not fit all parts and support bases. Try fewer parts or a manual orientation. Your plate has not been changed.")
        }
        try check()
        progress("Generating supports…")
        let plan = try SLASupports.plan(arranged,settings: settings,thickness: thickness,
                                        isCancelled: { isCancelled() || Task.isCancelled })
        try check()
        guard !plan.pillars.isEmpty else {
            throw ModelError.invalid("Auto-prepare could not create support contacts. Check mesh normals and orientation. Your plate has not been changed.")
        }
        // Recheck actual pad/contact extents, not just the packing envelopes.
        let halfX = Double(BuildPlate.size.x/2), halfY = Double(BuildPlate.size.y/2)
        for p in plan.pillars {
            let radius = p.onPart ? settings.pillarRadius : Double(padRadius)
            guard abs(p.x)+radius <= halfX+0.001, abs(p.y)+radius <= halfY+0.001,
                  p.top <= Double(BuildPlate.size.z)+0.001 else {
                throw ModelError.invalid("A support exceeds the build volume. Your plate has not been changed.")
            }
        }
        for object in arranged {
            let b = object.worldBounds
            guard plan.pillars.contains(where: {
                $0.x >= Double(b.minimum.x)-0.001 && $0.x <= Double(b.maximum.x)+0.001 &&
                $0.y >= Double(b.minimum.y)-0.001 && $0.y <= Double(b.maximum.y)+0.001
            }) else {
                throw ModelError.invalid("No support contacts were found for \(object.name). Check the mesh before preparing it.")
            }
        }
        return Result(objects: arranged,supports: plan)
    }
    private static func orientations(_ object: SceneObject,margin: Float,lift: Float,
                                     isCancelled: @Sendable () -> Bool) throws -> [Candidate] {
        guard object.transform.isValid else { throw ModelError.invalid("\(object.name) has an invalid transform.") }
        let matrix = object.transform.matrix, mesh = object.mesh, bounds = mesh.bounds
        let center = object.worldBounds.center
        let corners = [bounds.minimum.x,bounds.maximum.x].flatMap { x in
            [bounds.minimum.y,bounds.maximum.y].flatMap { y in
                [bounds.minimum.z,bounds.maximum.z].map { z -> SIMD3<Float> in
                    let p = matrix*SIMD4(x,y,z,1); return SIMD3(p.x,p.y,p.z)-center
                }
            }
        }
        // Sample across the complete index buffer; work per orientation stays bounded for CAD meshes.
        let step = max(1,(mesh.triangleCount+2047)/2048)
        var samples: [Sample] = []
        for triangle in stride(from: 0,to: mesh.triangleCount,by: step) {
            if isCancelled() || Task.isCancelled { throw CancellationError() }
            let i = triangle*3
            let points = (0..<3).map { k -> SIMD3<Float> in
                let p = matrix*SIMD4(mesh.positions[Int(mesh.indices[i+k])],1)
                return SIMD3(p.x,p.y,p.z)-center
            }
            let cross = simd_cross(points[1]-points[0],points[2]-points[0]), twiceArea = simd_length(cross)
            if twiceArea > 1e-8 {
                samples.append(Sample(normal: cross/twiceArea,center: (points[0]+points[1]+points[2])/3,area: twiceArea/2))
            }
        }
        guard !samples.isEmpty else { throw ModelError.invalid("\(object.name) has no usable surface triangles.") }
        let area = samples.reduce(Float(0)) { $0+$1.area }
        guard area.isFinite, area > 0 else { throw ModelError.invalid("\(object.name) has an unsupported surface size.") }
        let diagonal = max(simd_length(object.worldBounds.size),1)
        let bases: [simd_quatf] = [simd_quatf(angle: 0,axis: [1,0,0]),
            simd_quatf(angle: .pi,axis: [1,0,0]),simd_quatf(angle: .pi/2,axis: [1,0,0]),
            simd_quatf(angle: -.pi/2,axis: [1,0,0]),simd_quatf(angle: .pi/2,axis: [0,1,0]),
            simd_quatf(angle: -.pi/2,axis: [0,1,0])]
        var candidates: [Candidate] = []
        for base in bases {
            for tilt: Float in [0,25,40,55] {
                for yaw: Float in [0,90] {
                    if isCancelled() || Task.isCancelled { throw CancellationError() }
                    let q = simd_quatf(angle: yaw * .pi/180,axis: [0,0,1]) *
                            simd_quatf(angle: tilt * .pi/180,axis: simd_normalize(SIMD3<Float>(1,0.4,0))) * base
                    let b = Bounds(points: corners.map { q.act($0) }), size = b.size
                    guard size.x <= BuildPlate.size.x-2*margin, size.y <= BuildPlate.size.y-2*margin,
                          size.z+lift <= BuildPlate.size.z else { continue }
                    var down: Float = 0, flat: Float = 0, supportHeight: Float = 0
                    for sample in samples {
                        let n = q.act(sample.normal), d = max(0,-n.z), h = q.act(sample.center).z-b.minimum.z
                        down += sample.area*d
                        flat += sample.area*pow(abs(n.z),6)
                        supportHeight += sample.area*d*max(0,h)/diagonal
                    }
                    // Penalize broad horizontal faces, projected supported surface and long supports,
                    // balanced against build height and footprint. No surface is deemed cosmetic-safe.
                    let score = 1.8*flat/area + 0.8*down/area + 0.35*supportHeight/area +
                                0.18*size.z/diagonal + 0.1*size.x*size.y/(diagonal*diagonal)
                    var proposed = object
                    proposed.transform = object.transform.rotated(by: q,about: center)
                    candidates.append(Candidate(object: proposed,score: score,size: size))
                }
            }
        }
        return candidates.enumerated().sorted {
            $0.element.score == $1.element.score ? $0.offset < $1.offset : $0.element.score < $1.element.score
        }.map(\.element)
    }
}
