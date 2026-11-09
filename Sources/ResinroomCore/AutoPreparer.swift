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
        var tilted = false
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
        var settings = settings
        let baseline = SLASupports.Settings(preset:.medium)
        settings.spacing = min(settings.spacing,baseline.spacing)
        settings.tipRadius = max(settings.tipRadius,baseline.tipRadius)
        settings.pillarRadius = max(settings.pillarRadius,baseline.pillarRadius)
        settings.bracing = true
        settings.braceRadius = max(settings.braceRadius,min(baseline.braceRadius,settings.pillarRadius))
        let padRadius = Float(settings.padRadius)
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
        for strategy in 0..<(6+(choices.map(\.count).max() ?? 0)) {
            try check()
            let selected = choices.map { candidates -> Candidate in
                switch strategy {
                case 6...: return candidates[min(strategy-6,candidates.count-1)]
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
        // On a compact part every flat turn can outrank any tilt, and only a tilt avoids a face starting all at once.
        var tiltedLayout:[SceneObject]?
        do {
            let selected = choices.map { options in options.first(where: \.tilted) ?? options[0] }
            let arranged = try PlateArranger.arrange(selected.map(\.object),spacing: spacing,margin: margin)
            layouts.append((arranged,selected.reduce(0) { $0+$1.score })); tiltedLayout = arranged
        } catch is CancellationError { throw CancellationError() }
        catch { /* A tilted layout doesn't fit; the others still stand. */ }
        let rankedLayouts = layouts.enumerated().sorted {
            $0.element.score == $1.element.score ? $0.offset<$1.offset:$0.element.score<$1.element.score
        }.map(\.element)
        guard !rankedLayouts.isEmpty else {
            throw ModelError.invalid("Auto-prepare could not fit all parts and support bases. Try fewer parts or a manual orientation. Your plate has not been changed.")
        }
        var candidates:[[SceneObject]] = []
        for layout in rankedLayouts {
            if !candidates.contains(where:{ $0.map(\.transform)==layout.objects.map(\.transform) }) { candidates.append(layout.objects) }
            if candidates.count==8 { break }
        }
        if let tiltedLayout,!candidates.contains(where:{ $0.map(\.transform)==tiltedLayout.map(\.transform) }) { candidates.append(tiltedLayout) }
        var prepared:([SceneObject],SLASupports.Plan)?
        var bestScore=Double.infinity,bestWarnings=Int.max
        let modelVolume = max(1, try objects.reduce(0.0) { total, object in
            let volume = try PrintEstimate.enclosedMillimetresCubed(object.mesh, checkCancellation: check)
            return total + volume * Double(abs(simd_determinant(object.transform.matrix))) / 1000
        })
        var lastFailure="No fitting orientation produced complete support contacts."
        var bestHasCoverage=false,completeLayouts=0
        // Joint orientation/support feasibility: a fitting rectangle alone is not
        // enough. Try the next scored layout if its starts cannot be supported.
        func consider(_ objects:[SceneObject],quality:Double,label:String) throws {
            try check()
            progress(label)
            do {
                let plan=try SLASupports.plan(objects,settings:settings,thickness:thickness,
                                             isCancelled:{ isCancelled() || Task.isCancelled })
                try check()
                if (plan.diagnostics?.unresolvedStarts ?? 0)>0 {
                    lastFailure="\(plan.diagnostics!.unresolvedStarts) starts could not be supported in a candidate layout."
                    return
                }
                if plan.pillars.isEmpty { lastFailure="No support contacts were found.";return }
                let gaps=plan.diagnostics?.unresolvedSurfaceRegions ?? 0
                let complete=gaps==0
                // Full sampled coverage wins. If straight-shaft routing cannot
                // reach every region, retain the best explicitly flagged layout
                // rather than silently claiming that it is print-ready.
                // After that, a layout with nothing left to warn about beats one the user would have to fix themselves:
                // a large area starting at once, or a hollow that traps resin.
                let suddenArea=(plan.diagnostics?.largestFlatStep ?? 0)>SupportReport.largeFlatLayer ? 1:0
                let warnings=suddenArea+(plan.diagnostics?.cupPoints.count ?? 0)
                let score=quality+0.8*log1p(SLASupports.volume(plan)/modelVolume)+0.25*log1p(Double(gaps))
                if (complete && !bestHasCoverage) || (complete==bestHasCoverage && (warnings,score)<(bestWarnings,bestScore)) {
                    bestHasCoverage=complete;bestScore=score;prepared=(objects,plan);bestWarnings=warnings
                }
                if complete {completeLayouts += 1}
            } catch is CancellationError { throw CancellationError() }
            catch { lastFailure=error.localizedDescription }
        }
        func quality(_ objects:[SceneObject]) -> Double {
            Double(rankedLayouts.first { $0.objects.map(\.transform)==objects.map(\.transform) }?.score ?? 0)
        }
        for (index,objects) in candidates.enumerated() {
            try consider(objects,quality:quality(objects),label:"Generating adaptive supports · layout \(index+1)/\(candidates.count)…")
            // Three good layouts are enough, unless the best still leaves a warning.
            if completeLayouts>=3 && bestWarnings==0 { break }
        }
        // Still a warning: turn each layout over and try again. A hollow that traps resin one way up usually drains the
        // other, and turning a part over about its own middle keeps the space it takes on the plate.
        if prepared == nil || bestWarnings>0 {
            let turned=candidates.prefix(5).map { layout in layout.map { object -> SceneObject in
                var copy=object
                copy.transform=object.transform.rotated(by:simd_quatf(angle:.pi,axis:[1,0,0]),about:object.worldBounds.center)
                copy.dropToPlate()
                return copy
            } }
            for (index,objects) in turned.enumerated() where bestWarnings>0 || prepared == nil {
                try consider(objects,quality:quality(candidates[index]),label:"Trying layout \(index+1) turned over…")
            }
        }
        guard let (arranged,plan)=prepared else {
            throw ModelError.invalid("Adaptive preparation could not find a supportable layout. \(lastFailure) Inspect the model or try a manual orientation. Your plate has not been changed.")
        }
        // Recheck actual pad/contact extents, not just the packing envelopes.
        let halfX = Double(BuildPlate.size.x/2), halfY = Double(BuildPlate.size.y/2)
        for p in plan.shafts {
            let radius = p.onPart ? (p.shaftRadius ?? settings.pillarRadius) : Double(padRadius)
            guard abs(p.x)+radius <= halfX+0.001, abs(p.y)+radius <= halfY+0.001,
                  p.top <= Double(BuildPlate.size.z)+0.001 else {
                throw ModelError.invalid("A support exceeds the build volume. Your plate has not been changed.")
            }
        }
        for object in arranged {
            let b = object.worldBounds
            guard plan.pillars.contains(where: {
                $0.contactPoint.x >= Double(b.minimum.x)-0.001 && $0.contactPoint.x <= Double(b.maximum.x)+0.001 &&
                $0.contactPoint.y >= Double(b.minimum.y)-0.001 && $0.contactPoint.y <= Double(b.maximum.y)+0.001
            }) else {
                throw ModelError.invalid("No support contacts were found for \(object.name). Check the mesh before preparing it.")
            }
        }
        return Result(objects: arranged,supports: plan)
    }
    private static func orientations(_ object: SceneObject,margin: Float,lift: Float,
                                     isCancelled: @Sendable () -> Bool) throws -> [Candidate] {
        guard object.transform.isValid else { throw ModelError.invalid("\(object.name) has an invalid transform.") }
        var object = object
        let center = object.worldBounds.center
        // Search a repeatable model-relative frame, independent of its current manual rotation.
        object.transform = object.transform.rotated(by:object.transform.orientation.inverse,about:center)
        let matrix = object.transform.matrix, mesh = object.mesh
        // Sample across the complete index buffer; work per orientation stays bounded for CAD meshes.
        let step = max(1,(mesh.triangleCount+65535)/65536)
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
        let dimensions = [object.worldBounds.size.x,object.worldBounds.size.y,object.worldBounds.size.z].sorted()
        let thinShell = dimensions[0]/max(dimensions[1],0.001) < 0.4
        // Dominant surface normal, area weighted: insensitive to CAD tessellation density.
        var dominant = samples.max(by: { $0.area < $1.area })!.normal
        for _ in 0..<16 {
            var next = SIMD3<Float>.zero
            for sample in samples { next += sample.normal*simd_dot(sample.normal,dominant)*sample.area }
            if simd_length_squared(next)>1e-10 { dominant = simd_normalize(next) }
        }
        let bases: [simd_quatf] = [simd_quatf(angle: 0,axis: [1,0,0]),
            simd_quatf(angle: .pi,axis: [1,0,0]),simd_quatf(angle: .pi/2,axis: [1,0,0]),
            simd_quatf(angle: -.pi/2,axis: [1,0,0]),simd_quatf(angle: .pi/2,axis: [0,1,0]),
            simd_quatf(angle: -.pi/2,axis: [0,1,0])]
        var candidates: [Candidate] = []
        for base in bases {
            for tilt: Float in [0,20,30,40,50,60] {
                for yaw: Float in [0,90] {
                    if isCancelled() || Task.isCancelled { throw CancellationError() }
                    let q = simd_quatf(angle: yaw * .pi/180,axis: [0,0,1]) *
                            simd_quatf(angle: tilt * .pi/180,axis: simd_normalize(SIMD3<Float>(1,0.4,0))) * base
                    var proposed = object
                    proposed.transform = object.transform.rotated(by:q,about:center)
                    let b = proposed.worldBounds, size = b.size
                    guard size.x <= BuildPlate.size.x-2*margin, size.y <= BuildPlate.size.y-2*margin,
                          size.z+lift <= BuildPlate.size.z else { continue }
                    var down: Float = 0, flat: Float = 0, supportHeight: Float = 0
                    for sample in samples {
                        let n = q.act(sample.normal), d = max(0,-n.z), h = q.act(sample.center).z+center.z-b.minimum.z
                        down += sample.area*d
                        flat += sample.area*pow(abs(n.z),6)
                        supportHeight += sample.area*d*max(0,h)/diagonal
                    }
                    // Penalize broad horizontal faces, projected supported surface and long supports,
                    // balanced against build height and footprint. No surface is deemed cosmetic-safe.
                    let inclination = abs(q.act(dominant).z)
                    // Shallow enclosures benefit from a broad, stable inclined start rather
                    // than standing a large cosmetic shell on a narrow edge.
                    let shellPenalty:Float = thinShell ? 8*pow(inclination-cos(40*Float.pi/180),2):0
                    let score = shellPenalty + (tilt == 0 ? 0.6:0) + 2.8*flat/area + 0.8*down/area + 1.1*supportHeight/area +
                                3.0*pow(size.z/diagonal,2) + 0.1*size.x*size.y/(diagonal*diagonal)
                    candidates.append(Candidate(object: proposed,score: score,size: size,tilted: tilt > 0))
                }
            }
        }
        let ranked = candidates.enumerated().sorted {
            $0.element.score == $1.element.score ? $0.offset < $1.offset : $0.element.score < $1.element.score
        }.map(\.element)
        // Keep compact alternatives available for a crowded plate. The unrefined
        // candidates receive the maximum refinement penalty, so cheap scoring
        // cannot unfairly beat a carefully evaluated preferred orientation.
        var refined:[Candidate] = ranked.dropFirst(12).map { candidate in
            var candidate = candidate; candidate.score += 1.05; return candidate
        }
        // Refine the best dozen rather than slicing every candidate.
        var sections:[(candidate:Candidate,areas:[Double])] = []
        for candidate in ranked.prefix(12) {
            if isCancelled() || Task.isCancelled { throw CancellationError() }
            var grounded = candidate.object; grounded.dropToPlate()
            let slicer = try MeshSlicer(objects:[grounded])
            var areas:[Double] = []
            for layer in 0..<24 {
                if isCancelled() || Task.isCancelled { throw CancellationError() }
                let z = (Double(layer)+0.5)*slicer.height/24
                let segments = slicer.segments(at:z)
                let twice = segments.reduce(0.0) { $0+$1.p.x*$1.q.y-$1.q.x*$1.p.y }
                areas.append(abs(twice)*0.5)
            }
            sections.append((candidate,areas))
        }
        // Layer size is compared between orientations in mm², so one that spreads the part wider can't look smaller.
        let largestPeak = max(sections.map { $0.areas.max() ?? 0 }.max() ?? 0,1)
        for (original,areas) in sections {
            var candidate = original
            let peak = areas.max() ?? 0
            let mean = areas.reduce(0,+)/24
            let jumps = zip(areas,areas.dropFirst()).map { abs($0-$1) }.max() ?? 0
            candidate.score += Float(0.65*peak/largestPeak+0.25*jumps/max(peak,1)+0.15*(peak-mean)/max(peak,1))
            refined.append(candidate)
        }
        return refined.enumerated().sorted {
            $0.element.score == $1.element.score ? $0.offset < $1.offset:$0.element.score < $1.element.score
        }.map(\.element)
    }
}
