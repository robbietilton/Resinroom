import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ResinroomCore

/// Opens a .pp1 read-only and renders one decoded layer at a time. Decoding is serialized so scrubbing
/// never holds more than one full-resolution layer (~68 MB on the P1) in memory.
@MainActor
final class PrintPreview: ObservableObject {
    @Published private(set) var plate: PlateSlice?
    /// The last finished plate checks and the parts they were for (see `PlateChecks.held`). Not published: they only
    /// fill the gap while a new slice runs.
    var heldChecks: [PlateCheck] = []
    var heldParts: [UUID: PlateChecks.PartPrint] = [:]
    @Published private(set) var file: PP1File?
    @Published private(set) var plateError: String?
    @Published private(set) var currentIssues: [String] = []
    @Published private(set) var estimatedVolume: Double?
    @Published private(set) var estimatedSeconds: Double?
    /// The supports as sliced, one piece per group of parts, so a selected part's supports can show as selected.
    @Published private(set) var sliceSupports: [SupportPreviewCache.MeshInstance] = []
    var cutHeight: Float? {
        let layer = renderedIndex ?? layerIndex
        if let plate { return Float(Double(layer+1)*plate.thickness - plate.lift) }
        return fileLayerTops.indices.contains(layer) ? Float(fileLayerTops[layer]) : nil
    }
    /// What the viewport draws while cut: the cut height, its section, and the supports sliced with it.
    struct Cut { var height: Float; var image: CGImage?; var detail: CGImage?; var detailRect: CGRect?; var supports: [SupportPreviewCache.MeshInstance]; var lift: Float }
    /// The last cut, kept on screen while the plate re-slices (an edit made while cut) so the view doesn't flash uncut.
    @Published private(set) var heldCut: Cut?
    /// The cut to draw: the held one until the new slice has drawn its first layer.
    var shownCut: Cut? {
        if let heldCut { return heldCut }
        guard let height = cutHeight else { return nil }
        return Cut(height: height, image: image, detail: detailImage, detailRect: detailRect, supports: sliceSupports, lift: Float(plate?.lift ?? 0))
    }
    /// For an opened file: the top of each layer above the plate, in mm.
    private var fileLayerTops: [Double] = []

    /// In Prepare: whether the model is cut at `layerIndex`. Off means the layer bar sits at the top and nothing is cut.
    @Published private(set) var cutActive = false

    private var plateRevision: UUID?
    private var plateTask: Task<Void, Never>?

    /// Stop work as soon as a part changes. Keep the previous cut visible while
    /// waiting for the new supports. Opened print files have no plate revision.
    func cancelObsoleteWork(for revision: UUID) {
        guard let plateRevision, plateRevision != revision else { return }
        self.plateRevision = nil
        generation = UUID()
        plateTask?.cancel()
        checkTask?.cancel()
        settleTask?.cancel()
        if isChecking { isChecking = false }
        if isOpening { isOpening = false }
    }

    var layerCount: Int { plate?.count ?? file?.layers.count ?? 0 }
    var aspect: CGSize {
        if let file { return CGSize(width: file.machine.printSize.x, height: file.machine.printSize.y) }
        if let plate {
            return CGSize(width: Double(plate.raster.width) * plate.raster.pitchX,
                          height: Double(plate.raster.height) * plate.raster.pitchY)
        }
        return CGSize(width: Double(BuildPlate.size.x), height: Double(BuildPlate.size.y))
    }

    @Published private(set) var name = ""
    /// Changing layer draws the coarse slice straight away; islands and the sharp area follow once you pause.
    @Published var layerIndex = 0 { didSet { if layerIndex != oldValue { settledIndex = nil; requestRender(); scheduleSettle() } } }
    @Published private(set) var image: CGImage?
    /// The part of the plate with anything on it, as fractions of the slice image (x across, y by row).
    /// The slice view frames this instead of the whole plate. Nil until known.
    @Published private(set) var contentRect: CGRect? { didSet { if contentRect != oldValue { scheduleSettle() } } }
    /// The shown layer again, sharp, for just the zoomed area. The plate-wide `image` is coarse so slicing and
    /// checks stay fast; this one is drawn on top of it. `detailRect` is where it sits, like `contentRect`.
    @Published private(set) var detailImage: CGImage?
    @Published private(set) var detailRect: CGRect?
    /// The layer the sharp image and island marks belong to; they only show while that layer is shown.
    @Published private(set) var settledIndex: Int?
    private var settleTask: Task<Void, Never>?
    @Published private(set) var renderedIndex: Int?
    @Published private(set) var litPixels: Int?
    @Published private(set) var isOpening = false
    @Published var errorMessage: String?
    struct Issue: Identifiable, Sendable {
        let layer: Int
        let message: String
        var location: SIMD2<Double>? = nil
        var id: String {
            if let location { return "island-\(layer)-\(location.x)-\(location.y)" }
            return "\(layer):\(message)"
        }
        var isError:Bool { location != nil || message.localizedCaseInsensitiveContains("cannot") }
    }
    @Published private(set) var issues: [Issue] = []
    @Published private(set) var warningLayers: [Int: Bool] = [:]
    private(set) var currentIslandLocations: [SIMD2<Double>] = []
    @Published private(set) var checkedLayers = 0
    @Published private(set) var isChecking = false
    private var checkTask: Task<Void, Never>?
    private var rendering = false
    private var generation = UUID()

    func estimates(for revision: UUID) -> (seconds: Double?, volume: Double?) {
        guard plateRevision == revision, plate != nil else { return (nil, nil) }
        return (estimatedSeconds, estimatedVolume)
    }

    /// `supports`: Prepare's plan for these parts, so a part that only slid or spun keeps its supports here too.
    func slicePlate(objects: [SceneObject], material: MaterialProfile?, settings: SLASupports.Settings?, supports planned: SLASupports.Plan? = nil, revision: UUID) {
        guard plateRevision != revision || (plate == nil && !isOpening) else { return }
        plateTask?.cancel(); checkTask?.cancel(); plateRevision = revision
        generation = UUID(); let token = generation
        if cutActive, plate != nil { heldCut = shownCut } else if !cutActive { heldCut = nil }
        plate = nil; file = nil; image = nil; plateError = nil; contentRect = nil
        detailImage = nil; detailRect = nil; settledIndex = nil
        estimatedVolume = nil; estimatedSeconds = nil; sliceSupports = []
        renderedIndex = nil; currentIssues = []; issues = []; warningLayers = [:]; currentIslandLocations = []; checkedLayers = 0; isChecking = false
        name = "Current plate"; isOpening = !objects.isEmpty
        guard !objects.isEmpty else { heldCut = nil; plateError = "Add models in Prepare to preview their layers."; return }
        let thickness = material?.layerHeight ?? 0.05
        plateTask = Task {
            let worker = Task.detached(priority: .userInitiated) {
                try PlateSlice(objects: objects, thickness: thickness, supports: settings, planned: planned,
                               isCancelled: { Task.isCancelled })
            }
            do {
                let result = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                guard generation == token, !Task.isCancelled else { return }
                plate = result; isOpening = false
                let footprint = objects.filter(\.isVisible).map(\.worldBounds)
                contentRect = Self.plateFraction(footprint)
                estimatedSeconds = PrintEstimate.seconds(layers: result.count, material: material)
                if let plan = result.supports {
                    let pieces = try await Task.detached(priority: .utility) { try plan.partPreviews() }.value
                    guard generation == token else { return }
                    sliceSupports = pieces.map { SupportPreviewCache.MeshInstance(raft: $0.raft, rods: $0.rods, objectIDs: $0.objectIDs) }
                    // Pads and leaning supports can reach past the parts.
                    let boxes = pieces.compactMap(\.bounds)
                    if !boxes.isEmpty {
                        contentRect = Self.plateFraction(footprint + boxes,
                                                         width: Double(result.raster.width) * result.raster.pitchX,
                                                         height: Double(result.raster.height) * result.raster.pitchY)
                    }
                }
                checkLayers(plate: result, revision: token)
                // A cut stays where it was across a re-slice; otherwise the whole plate shows.
                let top = max(result.count-1,0)
                layerIndex = cutActive ? min(layerIndex, top) : top
                if layerIndex >= top { cutActive = false; heldCut = nil }
                requestRender(); scheduleSettle()
            } catch {
                guard generation == token else { return }
                isOpening = false; heldCut = nil; plateError = error.localizedDescription
            }
        }
    }

    /// World XY boxes as fractions of the plate image: the image spans the plate, centred on the origin.
    private static func plateFraction(_ boxes: [Bounds], width w: Double = Double(BuildPlate.size.x), height h: Double = Double(BuildPlate.size.y)) -> CGRect? {
        guard !boxes.isEmpty, w > 0, h > 0 else { return nil }
        let x0 = boxes.map { Double($0.minimum.x) }.min()!, x1 = boxes.map { Double($0.maximum.x) }.max()!
        let y0 = boxes.map { Double($0.minimum.y) }.min()!, y1 = boxes.map { Double($0.maximum.y) }.max()!
        return CGRect(x: x0 / w + 0.5, y: y0 / h + 0.5, width: (x1 - x0) / w, height: (y1 - y0) / h)
    }

    func choose() -> Bool {
        let panel = NSOpenPanel(); panel.allowsMultipleSelection = false
        // Every Anycubic printer whose print file is a Workshop zip (P1, P1 Max, M7 family, Mono 4 Ultra).
        panel.allowedContentTypes = PrinterDefinition.all.filter { $0.file.format == .anycubicPP1 }
            .compactMap { UTType(filenameExtension: $0.file.extension) }
        panel.message = "Open an Anycubic print file to inspect its layers. The file is not modified."
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        open(url); return true
    }

    func open(_ url: URL) {
        plateTask?.cancel(); plate = nil; plateRevision = nil; plateError = nil; contentRect = nil; heldCut = nil
        detailImage = nil; detailRect = nil; settledIndex = nil
        sliceSupports = []; estimatedVolume = nil; estimatedSeconds = nil
        checkTask?.cancel(); issues = []; warningLayers = [:]; currentIslandLocations = []; checkedLayers = 0; isChecking = false
        let revision = UUID(); generation = revision
        cutActive = false; fileLayerTops = []
        isOpening = true; file = nil; image = nil; renderedIndex = nil; litPixels = nil
        name = url.lastPathComponent
        Task {
            do {
                let file = try await Task.detached(priority: .userInitiated) { () -> PP1File in
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    let file = try PP1File(url: url)
                    return file
                }.value
                guard generation == revision else { return }
                estimatedVolume = file.summary?.volume; estimatedSeconds = file.summary?.printTime
                var top = 0.0
                fileLayerTops = file.layers.map { top += $0.thickness; return top }
                self.file = file; isOpening = false
                checkLayers(file: file, revision: revision)
                layerIndex = max(file.layers.count-1,0); requestRender(); scheduleSettle()
            } catch {
                guard generation == revision else { return }
                isOpening = false; errorMessage = error.localizedDescription
            }
        }
    }

    func step(_ delta: Int) {
        guard layerCount > 0 else { return }
        setCut(min(max(layerIndex + delta, 0), layerCount - 1))
    }
    /// Cuts at a layer; the top layer or nil means no cut.
    func setCut(_ layer: Int?) {
        heldCut = nil
        let top = max(layerCount - 1, 0)
        guard let layer, layerCount > 0, layer < top else {
            cutActive = false
            if layerCount > 0 { layerIndex = top }
            return
        }
        layerIndex = max(layer, 0); cutActive = true
    }
    /// Whether the slice belongs to this plate revision.
    func matches(_ revision: UUID) -> Bool { plateRevision == revision }
    /// A point on a layer, given as fractions of the slice image, in model space (mm). Nil for an opened file.
    func modelPoint(_ location: SIMD2<Double>?, layer: Int) -> SIMD3<Float>? {
        guard let location, let plate else { return nil }
        let w = Double(plate.raster.width) * plate.raster.pitchX
        let h = Double(plate.raster.height) * plate.raster.pitchY
        return SIMD3(Float((location.x - 0.5) * w), Float((location.y - 0.5) * h),
                     Float((Double(layer) + 0.5) * plate.thickness - plate.lift))
    }

    private func checkLayers(file: PP1File? = nil, plate: PlateSlice? = nil, revision: UUID) {
        isChecking = true
        checkTask = Task {
            let worker = Task.detached(priority: .utility) { [weak self] () throws -> ([Issue], Int, Double, [Int: Bool]) in
                let count = plate?.count ?? file?.layers.count ?? 0
                var issues: [Issue] = [], total = 0, volume = 0.0
                var warningLayers: [Int: Bool] = [:]
                var previous: LayerRaster?, floating: [UInt8]?
                // An opened file has no parts to measure, so frame its slice on the pixels it lights.
                var lit: (x0: Int, y0: Int, x1: Int, y1: Int)?, litSize = (1, 1)
                var nextUpdate = ContinuousClock.now
                // The plate's layers are drawn and checked a batch at a time, on every core.
                var checked: [PlateSlice.CheckedLayer] = [], batchStart = 0
                for i in 0..<count {
                    try Task.checkCancellation()
                    var messages: [String] = []
                    do {
                        let raster: LayerRaster, islands: IslandAnalysis
                        if let plate {
                            if i - batchStart >= checked.count {
                                let layers = i..<min(i + PlateSlice.checkBatch, count)
                                checked = try plate.check(layers, previous: checked.last); batchStart = i
                            }
                            let layer = checked[i - batchStart]
                            raster = layer.raster; islands = layer.islands; messages = layer.issues
                            volume += layer.millilitres
                        } else if let file {
                            raster = try file.layer(i).downsampled(factor: 8)
                            messages = raster.basicIssues
                            islands = try IslandAnalysis.inspect(raster, previous: previous, previousFloating: floating)
                        } else { throw CancellationError() }
                        if plate == nil {
                            litSize = (raster.width, raster.height)
                            for row in 0..<raster.height {
                                let start = row * raster.width
                                guard let first = raster.pixels[start..<start+raster.width].firstIndex(where: { $0 > 0 }) else { continue }
                                let last = raster.pixels[start..<start+raster.width].lastIndex(where: { $0 > 0 })!
                                let a = first - start, b = last - start
                                lit = lit.map { (min($0.x0, a), min($0.y0, row), max($0.x1, b), max($0.y1, row)) } ?? (a, row, b, row)
                            }
                        }
                        floating = islands.floating
                        if islands.count > 0 {
                            // Keep the layer bar aggregated, but each island needs its own
                            // object assignment, viewport mark and repair attempt.
                            warningLayers[i] = true
                            total += islands.count
                            for location in islands.locations(in: raster, limit: 200 - issues.count) {
                                issues.append(Issue(layer: i, message: "Unsupported island", location: location))
                            }
                        }
                        previous = raster
                    } catch is CancellationError { throw CancellationError() }
                    catch { previous = nil; floating = nil; messages = ["Layer cannot be analyzed: " + error.localizedDescription] }
                    for message in messages {
                        total += 1
                        let issue = Issue(layer: i, message: message)
                        warningLayers[i] = (warningLayers[i] ?? false) || issue.isError
                        if issues.count < 200 { issues.append(issue) }
                    }
                    // A progress notification also updates the Metal view. Check
                    // every layer, but limit how often the UI has to redraw.
                    if i == count-1 || ContinuousClock.now >= nextUpdate {
                        nextUpdate = ContinuousClock.now.advanced(by: .milliseconds(100))
                        let found = issues, marks = warningLayers
                        let area = lit.map { CGRect(x: Double($0.x0) / Double(litSize.0), y: Double($0.y0) / Double(litSize.1),
                                                    width: Double($0.x1 - $0.x0 + 1) / Double(litSize.0),
                                                    height: Double($0.y1 - $0.y0 + 1) / Double(litSize.1)) }
                        Task { @MainActor [weak self] in
                            guard let self, self.generation == revision, self.isChecking, self.checkedLayers <= i+1 else { return }
                            if self.plate == nil, let area { self.contentRect = area }
                            self.checkedLayers = i+1
                            self.issues = found; self.warningLayers = marks
                        }
                    }
                }
                return (issues, total, volume, warningLayers)
            }
            do {
                let result = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                guard generation == revision else { return }
                issues = result.0; warningLayers = result.3
                if plate != nil { estimatedVolume = result.2 }
                checkedLayers = plate?.count ?? file?.layers.count ?? 0; isChecking = false
            } catch {
                guard generation == revision else { return }
                isChecking = false
            }
        }
    }

    /// The zoomed area with room to spare, so the view's own margin stays inside the sharp part.
    private var detailArea: CGRect? {
        guard let content = contentRect else { return nil }
        let plate = aspect
        let margin = max(6, max(content.width * plate.width, content.height * plate.height) * 0.2) // mm
        let area = content.insetBy(dx: -margin / plate.width, dy: -margin / plate.height)
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        return area.isNull || area.width <= 0 || area.height <= 0 ? nil : area
    }

    /// The plate-wide layer plus the sharp zoomed area, on every step of a scroll or a drag. Only the latest layer is
    /// ever made; steps that come in meanwhile are skipped, not queued. Islands wait for a pause.
    private func requestRender() {
        guard !rendering, layerCount > 0, (0..<layerCount).contains(layerIndex) else { return }
        let file = file, plate = plate, area = detailArea, plateSize = aspect
        rendering = true
        let index = layerIndex, revision = generation
        // The background check already found this layer's islands, so it's red from its first frame.
        let hasIslands = issues.contains { $0.layer == index && $0.location != nil }
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<(CGImage?, Int, [String], CGImage?, CGRect?), Error> in
                Result {
                    var full: LayerRaster?
                    let raster: LayerRaster
                    if let plate { raster = try plate.layer(index) }
                    else if let file { full = try file.layer(index); raster = full!.downsampled(factor: 8) }
                    else { throw CancellationError() }
                    let sharp = try area.flatMap {
                        try Self.sharpLayer(index, area: $0, plate: plate, full: full,
                                            plateWidth: Double(plateSize.width), plateHeight: Double(plateSize.height))
                    }
                    let islands = hasIslands ? try IslandAnalysis.inspect(raster, previous: index == 0 ? nil : try Self.coarseLayer(index - 1, plate: plate, file: file)) : nil
                    let detail = sharp.flatMap { sharp in area.flatMap { Self.detailImage(sharp, area: $0, coarse: raster, islands: islands) } }
                    return (Self.image(raster, islands: islands?.mask ?? []), raster.litPixels, raster.basicIssues, detail, detail == nil ? nil : area)
                }
            }.value
            rendering = false
            guard generation == revision else { requestRender(); return }
            switch result {
            case .success(let (image, lit, warnings, detail, area)):
                // Shown even if the slider has moved on: the newest finished layer beats a frozen picture.
                if settledIndex == nil { // A settled pass for the current layer already drew more.
                    self.image = image; litPixels = lit; renderedIndex = index; currentIssues = warnings
                    currentIslandLocations = []
                    detailImage = detail; detailRect = area
                }
            case .failure(let error):
                image = nil; detailImage = nil; detailRect = nil; currentIslandLocations = []; renderedIndex = index
                currentIssues = ["Layer cannot be analyzed: "+error.localizedDescription]
                errorMessage = error.localizedDescription
            }
            heldCut = nil
            if layerIndex != index { requestRender() } // Catch up with the latest scrub position.
        }
    }

    /// Once the layer stops changing: islands (red, with marks) and the sharp image of the zoomed area.
    private func scheduleSettle() {
        settleTask?.cancel()
        guard layerCount > 0 else { return }
        let index = layerIndex, revision = generation
        settleTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard let self, !Task.isCancelled else { return }
            await self.settle(index, revision: revision)
        }
    }

    private func settle(_ index: Int, revision: UUID) async {
        guard (0..<layerCount).contains(index) else { return }
        let file = file, plate = plate, area = detailArea, plateSize = aspect
        let worker = Task.detached(priority: .userInitiated) { () -> (CGImage?, Int, [String], [SIMD2<Double>], CGImage?, CGRect?)? in
            var full: LayerRaster?
            let raster: LayerRaster
            if let plate { raster = try plate.layer(index) }
            else if let file { full = try file.layer(index); raster = full!.downsampled(factor: 8) }
            else { return nil }
            try Task.checkCancellation()
            let previous = index == 0 ? nil : try Self.coarseLayer(index - 1, plate: plate, file: file)
            let islands = try IslandAnalysis.inspect(raster, previous: previous)
            let warnings = raster.basicIssues + (islands.count > 0 ? ["\(islands.count) unsupported island region(s), highlighted red"] : [])
            let locations = islands.locations(in: raster)
            try Task.checkCancellation()
            var detail: CGImage?
            if let area {
                guard let sharp = try Self.sharpLayer(index, area: area, plate: plate, full: full,
                                                      plateWidth: Double(plateSize.width), plateHeight: Double(plateSize.height)) else { return nil }
                detail = Self.detailImage(sharp, area: area, coarse: raster, islands: islands)
            }
            return (islands.count > 0 ? Self.image(raster, islands: islands.mask) : nil, raster.litPixels,
                    warnings, locations, detail, detail == nil ? nil : area)
        }
        let result = await withTaskCancellationHandler { try? await worker.value } onCancel: { worker.cancel() }
        guard generation == revision, layerIndex == index, !Task.isCancelled, let result else { return }
        if let tinted = result.0 { image = tinted }
        litPixels = result.1; currentIssues = result.2; currentIslandLocations = result.3
        detailImage = result.4; detailRect = result.5
        renderedIndex = index; settledIndex = index
    }

    /// The zoomed area at full detail: re-sliced finely for a plate, cut from the full layer for an opened file.
    nonisolated private static func sharpLayer(_ index: Int, area: CGRect, plate: PlateSlice?, full: LayerRaster?,
                                               plateWidth w: Double, plateHeight h: Double) throws -> LayerRaster? {
        if let plate {
            return try plate.detail(index, region: PlateRect(x0: (area.minX - 0.5) * w, y0: (area.minY - 0.5) * h,
                                                             x1: (area.maxX - 0.5) * w, y1: (area.maxY - 0.5) * h))
        }
        guard let full else { return nil }
        let columns = Int(area.minX * Double(full.width))..<Int((area.maxX * Double(full.width)).rounded(.up))
        let rows = Int(area.minY * Double(full.height))..<Int((area.maxY * Double(full.height)).rounded(.up))
        return full.region(columns: columns, rows: rows, factor: max(1, (max(columns.count, rows.count) + 2399) / 2400))
    }

    nonisolated private static func coarseLayer(_ index: Int, plate: PlateSlice?, file: PP1File?) throws -> LayerRaster {
        if let plate { return try plate.layer(index) }
        if let file { return try file.layer(index).downsampled(factor: 8) }
        throw CancellationError()
    }

    /// Grey, straight from the layer's bytes with no per-pixel work. Unlit is black, which is fine where
    /// nothing shows through: the sharp image covers the coarse one across its whole area.
    nonisolated private static func opaqueImage(_ raster: LayerRaster) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(raster.pixels) as CFData) else { return nil }
        return CGImage(width: raster.width, height: raster.height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: raster.width,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// Unlit pixels are transparent: the 3D view's cut face uses that to leave out empty areas.
    /// The sharp image of the zoomed area. Islands were found on the coarse layer; carry them over so they stay red here too.
    nonisolated private static func detailImage(_ sharp: LayerRaster, area: CGRect, coarse: LayerRaster, islands: IslandAnalysis?) -> CGImage? {
        guard let islands, islands.count > 0 else { return opaqueImage(sharp) }
        let columnMap = (0..<sharp.width).map { min(Int((area.minX + (Double($0) + 0.5) / Double(sharp.width) * area.width) * Double(coarse.width)), coarse.width - 1) }
        var mask = [UInt8](repeating: 0, count: sharp.width * sharp.height)
        for y in 0..<sharp.height {
            let cy = min(Int((area.minY + (Double(y) + 0.5) / Double(sharp.height) * area.height) * Double(coarse.height)), coarse.height - 1)
            let coarseRow = cy * coarse.width, row = y * sharp.width
            for x in 0..<sharp.width { mask[row + x] = islands.mask[coarseRow + columnMap[x]] }
        }
        return image(sharp, islands: mask, opaque: true)
    }

    nonisolated private static func image(_ raster: LayerRaster, islands: [UInt8] = [], opaque: Bool = false) -> CGImage? {
        var pixels = [UInt8](repeating: 0,count: raster.pixels.count*4)
        raster.pixels.withUnsafeBufferPointer { source in
            pixels.withUnsafeMutableBufferPointer { out in
                for i in source.indices {
                    let value = source[i]
                    let red = !islands.isEmpty && islands[i] > 0 && value > 0
                    out[i*4] = red ? 255 : value; out[i*4+1] = red ? 45 : value
                    out[i*4+2] = red ? 55 : value; out[i*4+3] = opaque || value > 0 ? 255 : 0
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: raster.width,height: raster.height,bitsPerComponent: 8,bitsPerPixel: 32,bytesPerRow: raster.width*4,
                       space: CGColorSpaceCreateDeviceRGB(),bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),provider: provider,
                       decode: nil,shouldInterpolate: false,intent: .defaultIntent)
    }

}

/// Scrolling over the slice steps through layers, like dragging the layer slider. Small trackpad movements
/// add up, so one layer moves for a short swipe rather than for every tiny event.
/// Scrolling over the slice steps layers. The check is where the pointer is for each scroll, read from the slice's own
/// view, so scrolling anywhere else (the 3D view's zoom) is left alone.
struct LayerScroll: ViewModifier {
    let preview: PrintPreview
    func body(content: Content) -> some View {
        content.background(LayerScrollArea(preview: preview))
    }
}

private struct LayerScrollArea: NSViewRepresentable {
    let preview: PrintPreview
    func makeNSView(context: Context) -> AreaView { AreaView(preview: preview) }
    func updateNSView(_ view: AreaView, context: Context) { view.preview = preview }
    static func dismantleNSView(_ view: AreaView, coordinator: ()) { view.stop() }

    final class AreaView: NSView {
        var preview: PrintPreview
        private var monitor: Any?
        private var pending: CGFloat = 0
        init(preview: PrintPreview) { self.preview = preview; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, let window = self.window, event.window === window, !self.isHiddenOrHasHiddenAncestor,
                      self.bounds.contains(self.convert(event.locationInWindow, from: nil)) else { return event }
                if event.phase == .began || event.phase == .mayBegin { self.pending = 0 }
                let step: CGFloat = event.hasPreciseScrollingDeltas ? 8 : 1
                self.pending -= event.scrollingDeltaY // Flipped: the opposite of the system scroll direction.
                let layers = Int(self.pending / step)
                if layers != 0 { self.preview.step(layers); self.pending -= CGFloat(layers) * step }
                return nil
            }
        }
        func stop() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }
    }
}

struct PrintPreviewCommands: Commands {
    let preview: PrintPreview
    let workspace: Workspace
    private var editingText: Bool { NSApp.keyWindow?.firstResponder is NSTextView }
    var body: some Commands {
        CommandGroup(after: .sidebar) {
            Button("Layer Up") { if !editingText { preview.step(1) } }.configuredShortcut(.nextLayer)
            Button("Layer Down") { if !editingText { preview.step(-1) } }.configuredShortcut(.previousLayer)
            Divider()
            Button("Issue Above") { if !editingText { PlateChecks.jumpToIssue(direction: 1, workspace: workspace, preview: preview) } }
                .configuredShortcut(.nextIssue)
            Button("Issue Below") { if !editingText { PlateChecks.jumpToIssue(direction: -1, workspace: workspace, preview: preview) } }
                .configuredShortcut(.previousIssue)
            Divider()
        }
    }
}
