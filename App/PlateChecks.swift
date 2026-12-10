import Foundation
import simd
import ResinroomCore

/// One thing worth a look before printing: from the parts, their supports, or the sliced layers.
/// Prepare shows these as marks on the model, ticks on the layer bar and the issues chip.
struct PlateCheck: Identifiable, Equatable {
    enum Kind: Equatable { case island, unattachedSupport, unreachedSurface, skippedOverhang, suctionCup, flatArea, screenEdge, emptyLayer, unreadable, plate, part, offPlate }
    var id: String
    let kind: Kind
    let title: String
    /// What it means and what to do, in a sentence or two.
    let advice: String
    let isError: Bool
    var layers: ClosedRange<Int>? = nil
    /// Where it is, in model space (mm), when the check has a point.
    var point: SIMD3<Float>? = nil
    var part: UUID? = nil
    /// For checks without a point: lines on the plate (x, y in mm) drawn at the cut height, and where the callout
    /// points. Shown only while the model is cut on one of the check's layers.
    var outline: [[SIMD2<Float>]] = []
    var dashed = false
    var anchor: SIMD2<Float>? = nil
    var layer: Int? { layers?.lowerBound }
}

@MainActor
enum PlateChecks {
    /// Everything to check on the current plate, parts first, then by layer. Layer checks only count once the
    /// slice matches the plate, so marks never sit where a part used to be.
    static func list(workspace: Workspace, preview: PrintPreview) -> [PlateCheck] {
        var result: [PlateCheck] = []
        if preview.file != nil { return workspace.showExternalPrint ? layerChecks(preview) : [] }
        if !workspace.onPlateObjects.isEmpty, preview.matches(workspace.plateRevision), let error = preview.plateError {
            result.append(.init(id: "plate", kind: .plate, title: "Can't slice this plate", advice: error, isError: true))
        }
        if let problem = workspace.supportProblem {
            result.append(.init(id: "supports-failed", kind: .part, title: "Supports couldn't be planned", advice: problem, isError: true,
                                part: workspace.visibleObjects.first { $0.supports?.enabled == true }?.id))
        }
        for object in workspace.visibleObjects {
            var physical = object; physical.transform.position.z += Float(SupportScene.lift(for: object, defaults: nil))
            if !Workspace.isOnPlate(object) {
                let box = physical.worldBounds, plate = BuildPlate.size
                let tooBig = box.size.x > plate.x || box.size.y > plate.y
                // Its top, supports included, is above what the printer can build.
                let over = box.maximum.z - plate.z
                let (title, advice): (String, String) = tooBig ? ("Too big for the plate", "Won't be sliced or printed. Scale it down to fit.")
                    : over > 0.01 ? ("Too tall", "Exceeds build height by \(InterfaceUnit.current.format(Double(over)))")
                    : ("Off the plate", "Won't be sliced or printed. Drag it back on.")
                result.append(.init(id: "part-outside-\(object.id)", kind: .offPlate, title: title, advice: advice, isError: true, part: object.id))
            } else if let report = workspace.inspections[object.mesh.id], report.hasEdgeIssues {
                let edges = report.boundaryEdges + report.nonManifoldEdges + report.inconsistentEdges
                result.append(.init(id: "part-mesh-\(object.id)", kind: .part, title: "Mesh needs review",
                                    advice: "\(object.name) has \(edges.formatted()) broken edges, so it may slice with holes or gaps.",
                                    isError: false, part: object.id))
            }
            for notice in SupportReport.notices(part: object.id, entries: workspace.supportEntries) {
                result.append(.init(id: "part-supports-\(object.id)-\(notice.title)", kind: .part, title: notice.title,
                                    advice: notice.advice, isError: false, part: object.id))
            }
        }
        let immediate = result
        result = []
        guard preview.matches(workspace.plateRevision) else {
            let h = held(workspace: workspace, preview: preview, fresh: [])
            return immediate + h
        }
        if let plate = preview.plate, let diagnostics = plate.supports?.diagnostics {
            for (index, point) in diagnostics.unresolvedPoints.enumerated() {
                result.append(.init(id: "support-start-\(index)", kind: .unattachedSupport, title: "Support with nothing under it",
                                    advice: "This support doesn't reach the plate or a part. Edit supports here or reorient the part.",
                                    isError: true, layers: layerRange(point.z, plate), point: SIMD3<Float>(point)))
            }
            for (index, point) in diagnostics.unresolvedSurfacePoints.enumerated() {
                result.append(.init(id: "support-surface-\(index)", kind: .unreachedSurface, title: "Underside not supported",
                                    advice: "Supports can't reach here. Add one or reorient the part.",
                                    isError: false, layers: layerRange(point.z, plate), point: SIMD3<Float>(point)))
            }
            for (index, point) in diagnostics.skippedOverhangPoints.enumerated() {
                result.append(.init(id: "support-skipped-\(index)", kind: .skippedOverhang, title: "Overhang left unsupported",
                                    advice: "Your edits left an overhang here with no support. Add one back or check the layers.",
                                    isError: false, layers: layerRange(point.z, plate), point: SIMD3<Float>(point)))
            }
            for (index, point) in diagnostics.cupPoints.enumerated() {
                result.append(.init(id: "support-cup-\(index)", kind: .suctionCup, title: "Can trap resin",
                                    advice: "This pocket seals against the film as it prints and can pull like a suction cup. Turn its opening toward the plate, or add a hole near its lowest point.",
                                    isError: false, layers: layerRange(point.z, plate), point: SIMD3<Float>(point)))
            }
            // One per part: copies of a part each get their own mark.
            for (index, point) in diagnostics.largeFlatPoints.enumerated() {
                result.append(.init(id: "support-flat-\(index)", kind: .flatArea, title: "Large area starts at once", advice: "It all cures on one layer. Tilt the part so it builds up gradually.",
                                    isError: false, layers: layerRange(point.z, plate), point: SIMD3<Float>(point)))
            }
        }
        result += layerChecks(preview)
        // Issues belong to a part where possible, so the part's row in Objects can show them too.
        let parts = workspace.visibleObjects.map { ($0.id, $0.worldBounds) }
        let (halfX, halfY) = halfPlate
        for i in result.indices where result[i].part == nil {
            if let point = result[i].point {
                result[i].part = parts.first { _, box in
                    (box.minimum.x - 1...box.maximum.x + 1).contains(point.x) && (box.minimum.y - 1...box.maximum.y + 1).contains(point.y)
                        && (box.minimum.z - 1...box.maximum.z + 1).contains(point.z)
                }?.0
            } else if let layer = result[i].layer, let plate = preview.plate {
                // A whole-layer issue belongs to what spans that height; for the screen edge, what reaches nearest it.
                let z = Float((Double(layer) + 0.5) * plate.thickness - plate.lift)
                let spanning = workspace.onPlateObjects.map { ($0.id, $0.worldBounds) }.filter { (($0.1.minimum.z - 1)...($0.1.maximum.z + 1)).contains(z) }
                func reach(_ box: Bounds) -> Float { max(abs(box.minimum.x) / halfX, abs(box.maximum.x) / halfX, abs(box.minimum.y) / halfY, abs(box.maximum.y) / halfY) }
                result[i].part = (result[i].kind == .screenEdge ? spanning.max { reach($0.1) < reach($1.1) } : spanning.first)?.0
            }
        }
        // Hold the last finished results for parts that haven't changed until this slice and its checks finish, so
        // hiding or showing one part doesn't make every other part's marks blink out and back.
        let settled = preview.plate != nil && !preview.isChecking
        if settled {
            // Hidden parts keep their last results, so showing one again brings its marks straight back.
            let visible = Set(workspace.visibleObjects.map(\.id)), existing = Set(workspace.objects.map(\.id))
            let hidden = { (id: UUID?) in id.map { !visible.contains($0) && existing.contains($0) } ?? false }
            preview.heldChecks = result + preview.heldChecks.filter { hidden($0.part) }
            preview.heldParts = fingerprints(workspace.visibleObjects).merging(preview.heldParts.filter { hidden($0.key) }) { now, _ in now }
            return (immediate + result).sorted { ($0.layer ?? -1) < ($1.layer ?? -1) }
        }
        return (immediate + result + held(workspace: workspace, preview: preview, fresh: result)).sorted { ($0.layer ?? -1) < ($1.layer ?? -1) }
    }

    /// A viewport mark's identity: what it is and where, so a held mark and the same mark from the next slice are one
    /// mark and it never blinks while the overlay places the "new" one.
    static func markID(_ check: PlateCheck) -> String {
        guard let p = check.point else {
            guard check.id.hasPrefix("held-"), let part = check.part else { return check.id }
            return String(check.id.dropFirst("held-\(part)-".count))
        }
        func mm(_ v: Float) -> Int { Int((v * 100).rounded()) }
        return "\(check.kind)@\(mm(p.x)),\(mm(p.y)),\(mm(p.z))"
    }

    /// What decides a part's slice checks: where it is, its mesh and its supports. Visibility of other parts doesn't.
    struct PartPrint: Equatable { let transform: Transform; let mesh: UUID; let supports: ObjectSupports? }
    private static func fingerprints(_ objects: [SceneObject]) -> [UUID: PartPrint] {
        Dictionary(uniqueKeysWithValues: objects.map { ($0.id, PartPrint(transform: $0.transform, mesh: $0.mesh.id, supports: $0.supports)) })
    }
    /// Last finished checks for parts still shown and unchanged, minus any the new slice already found again.
    private static func held(workspace: Workspace, preview: PrintPreview, fresh: [PlateCheck]) -> [PlateCheck] {
        guard !preview.heldChecks.isEmpty else { return [] }
        let now = fingerprints(workspace.visibleObjects)
        return preview.heldChecks.compactMap { check in
            guard let part = check.part, let before = preview.heldParts[part], now[part] == before else { return nil }
            if fresh.contains(where: { $0.kind == check.kind && $0.part == part && $0.point.map { p in check.point.map { simd_distance(p, $0) < 0.01 } ?? false } ?? (check.point == nil) }) { return nil }
            var held = check; held.id = "held-\(part)-" + check.id // Indexed ids repeat between slices.
            return held
        }
    }

    /// One group per kind of problem, errors first: 44 unreachable spots are one thing to fix. Problems with a whole part
    /// stay separate per part, since each is its own fix.
    static func grouped(_ checks: [PlateCheck]) -> [[PlateCheck]] {
        var order: [String] = [], groups: [String: [PlateCheck]] = [:]
        for check in checks {
            let key = check.title + (check.layer == nil ? check.part?.uuidString ?? check.id : "")
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(check)
        }
        let rows = order.compactMap { groups[$0] }
        return rows.filter { $0[0].isError } + rows.filter { !$0[0].isError }
    }

    /// The layer to jump to from `current`: where the nearest issue above (+1) or below (-1) starts. Going down from
    /// inside a run of layers lands on that run's start first. Nil when there's none that way.
    static func issueLayer(from current: Int, direction: Int, in checks: [PlateCheck]) -> Int? {
        let starts = Set(checks.compactMap(\.layer))
        return direction > 0 ? starts.filter { $0 > current }.min() : starts.filter { $0 < current }.max()
    }

    /// Steps along the layer bar from issue to issue: up (+1) or down (-1). Past the top issue it goes to the whole plate
    /// (like Esc), past the bottom one to layer 1, and at either end it stays put, so the arrows run end to end.
    static func jumpToIssue(direction: Int, workspace: Workspace, preview: PrintPreview) {
        let inLayers = preview.cutActive || preview.file != nil
        if !inLayers && direction > 0 { return } // Already at the top: the whole plate.
        let from = inLayers ? preview.layerIndex : preview.layerCount
        if let layer = issueLayer(from: from, direction: direction, in: list(workspace: workspace, preview: preview)) {
            preview.setCut(layer)
        } else if direction > 0 {
            preview.setCut(nil) // Past the top issue: the whole plate.
        } else if preview.layerCount > 0, !(inLayers && preview.layerIndex == 0) {
            preview.setCut(0) // Past the bottom issue: layer 1.
        }
    }

    private static var halfPlate: (Float, Float) { (BuildPlate.size.x / 2, BuildPlate.size.y / 2) }

    /// The plate edges that what's on the plate reaches, from its footprint. All four when the footprint is unknown.
    private static func touchedSides(_ content: CGRect?) -> [[SIMD2<Float>]] {
        let (x, y) = halfPlate, near = 0.004
        let left = [SIMD2(-x, -y), SIMD2(-x, y)], right = [SIMD2(x, -y), SIMD2(x, y)]
        let front = [SIMD2(-x, -y), SIMD2(x, -y)], back = [SIMD2(-x, y), SIMD2(x, y)]
        guard let content else { return [front, right, back, left] }
        var sides: [[SIMD2<Float>]] = []
        if content.minY <= near { sides.append(front) }
        if content.maxX >= 1 - near { sides.append(right) }
        if content.maxY >= 1 - near { sides.append(back) }
        if content.minX <= near { sides.append(left) }
        return sides.isEmpty ? [front, right, back, left] : sides
    }

    private static func layerRange(_ z: Double, _ plate: PlateSlice) -> ClosedRange<Int> {
        let layer = min(max(Int(floor((z + plate.lift) / plate.thickness)), 0), max(plate.count - 1, 0))
        return layer...layer
    }

    /// Islands keep their own layer and point. Edge and empty-layer findings run in streaks, so consecutive layers
    /// become one check.
    private static func layerChecks(_ preview: PrintPreview) -> [PlateCheck] {
        var result: [PlateCheck] = []
        var streak: (kind: PlateCheck.Kind, layers: ClosedRange<Int>)?
        func closeStreak() {
            guard let current = streak else { return }
            let many = current.layers.count > 1
            let span = many ? "layers \(current.layers.lowerBound + 1)–\(current.layers.upperBound + 1)" : "layer \(current.layers.lowerBound + 1)"
            switch current.kind {
            case .screenEdge:
                let sides = touchedSides(preview.contentRect)
                result.append(.init(id: "edge-\(current.layers.lowerBound)", kind: .screenEdge, title: "Touches the screen edge",
                                    advice: "On \(span), exposure reaches the edge of the screen and may print cut off. Move parts inward.",
                                    isError: false, layers: current.layers, outline: sides, anchor: sides.first.map { ($0[0] + $0[1]) / 2 }))
            case .emptyLayer:
                let (x, y) = halfPlate
                result.append(.init(id: "empty-\(current.layers.lowerBound)", kind: .emptyLayer, title: many ? "Empty layers" : "Empty layer",
                                    advice: "Nothing prints on \(span), so the plate lifts without curing anything. Usually a gap between parts stacked above each other.",
                                    isError: false, layers: current.layers,
                                    outline: [[SIMD2(-x, -y), SIMD2(x, -y), SIMD2(x, y), SIMD2(-x, y), SIMD2(-x, -y)]], dashed: true,
                                    anchor: SIMD2(x, -y)))
            default: break
            }
            streak = nil
        }
        for issue in preview.issues.sorted(by: { $0.layer < $1.layer }) {
            let kind: PlateCheck.Kind
            if issue.message.contains("unsupported island") { kind = .island }
            else if issue.message.contains("screen edge") { kind = .screenEdge }
            else if issue.message == "Empty layer" { kind = .emptyLayer }
            else { kind = .unreadable }
            if kind == .screenEdge || kind == .emptyLayer {
                if let current = streak, current.kind == kind, current.layers.upperBound + 1 >= issue.layer {
                    streak = (kind, current.layers.lowerBound...max(current.layers.upperBound, issue.layer))
                } else { closeStreak(); streak = (kind, issue.layer...issue.layer) }
                continue
            }
            switch kind {
            case .island:
                result.append(.init(id: "island-\(issue.layer)", kind: .island, title: "Unsupported island",
                                    advice: "Starts in mid-air and will drift in the resin. Add a support under it.",
                                    isError: true, layers: issue.layer...issue.layer, point: preview.modelPoint(issue.location, layer: issue.layer)))
            default:
                result.append(.init(id: "layer-\(issue.layer)", kind: .unreadable, title: "Layer can't be checked",
                                    advice: issue.message, isError: true, layers: issue.layer...issue.layer))
            }
        }
        closeStreak()
        return result.sorted { ($0.layer ?? -1) < ($1.layer ?? -1) }
    }
}

/// Resin prices per 1 kg bottle: yours where you've set one, otherwise the Anycubic store price.
/// Yours are stored as JSON under `storageKey`, so views can watch them with `@AppStorage`.
enum ResinCost {
    static let storageKey = "resinPriceOverrides"
    static func overrides(_ json: String) -> [String: Double] {
        (try? JSONDecoder().decode([String: Double].self, from: Data(json.utf8))) ?? [:]
    }
    static func json(_ overrides: [String: Double]) -> String {
        (try? String(data: JSONEncoder().encode(overrides), encoding: .utf8)) ?? "{}"
    }
    static func perKilogram(_ resin: String?, overrides json: String) -> Double? {
        guard let resin else { return nil }
        return overrides(json)[resin] ?? ResinPrices.perKilogram[resin]
    }
}

