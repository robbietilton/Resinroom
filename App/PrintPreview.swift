import SwiftUI
import MetalKit
import AppKit
import UniformTypeIdentifiers
import ResinroomCore

/// Opens a .pp1 read-only and renders one decoded layer at a time. Decoding is serialized so scrubbing
/// never holds more than one full-resolution layer (~68 MB on the P1) in memory.
@MainActor
final class PrintPreview: ObservableObject {
    @Published private(set) var plate: PlateSlice?
    @Published private(set) var file: PP1File?
    @Published private(set) var plateError: String?
    @Published private(set) var currentIssues: [String] = []
    @Published private(set) var estimatedVolume: Double?
    @Published private(set) var estimatedSeconds: Double?
    @Published private(set) var sliceSupportMesh: Mesh?
    var cutHeight: Float? {
        guard let plate else { return nil }
        return Float(Double((renderedIndex ?? layerIndex)+1)*plate.thickness - plate.lift)
    }

    /// In Prepare: whether the model is cut at `layerIndex`. Off means the layer bar sits at the top and nothing is cut.
    @Published private(set) var cutActive = false
    /// Bumped by a keyboard step, so the layer bar can show its label for a moment.
    @Published private(set) var keyStepCount = 0

    private var plateRevision: UUID?
    private var plateTask: Task<Void, Never>?
    var layerCount: Int { plate?.count ?? file?.layers.count ?? 0 }
    var aspect: CGSize { if let file { return CGSize(width: file.machine.printSize.x, height: file.machine.printSize.y) }; return CGSize(width: 223, height: 126) }

    @Published private(set) var name = ""
    @Published private(set) var sourceURL: URL?
    @Published private(set) var thumbnail: NSImage?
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
        var id: String { "\(layer):\(message)" }
        var isError:Bool { message.localizedCaseInsensitiveContains("cannot") || message.localizedCaseInsensitiveContains("unsupported island") }
    }
    @Published private(set) var issues: [Issue] = []
    @Published private(set) var warningLayers: [Int: Bool] = [:]
    private(set) var currentIslandLocations: [SIMD2<Double>] = []
    @Published private(set) var issueCount = 0
    @Published private(set) var checkedLayers = 0
    @Published private(set) var isChecking = false
    private var checkTask: Task<Void, Never>?
    private var rendering = false
    private var generation = UUID()

    func estimates(for revision: UUID) -> (seconds: Double?, volume: Double?) {
        guard plateRevision == revision, plate != nil else { return (nil, nil) }
        return (estimatedSeconds, estimatedVolume)
    }

    func slicePlate(objects: [SceneObject], material: MaterialProfile?, settings: SLASupports.Settings?, revision: UUID) {
        guard plateRevision != revision || (plate == nil && !isOpening) else { return }
        plateTask?.cancel(); checkTask?.cancel(); plateRevision = revision
        generation = UUID(); let token = generation
        plate = nil; file = nil; image = nil; sourceURL = nil; thumbnail = nil; plateError = nil; contentRect = nil
        detailImage = nil; detailRect = nil; settledIndex = nil
        estimatedVolume = nil; estimatedSeconds = nil; sliceSupportMesh = nil
        renderedIndex = nil; currentIssues = []; issues = []; warningLayers = [:]; currentIslandLocations = []; issueCount = 0; checkedLayers = 0; isChecking = false
        name = "Current plate"; isOpening = !objects.isEmpty
        guard !objects.isEmpty else { plateError = "Add models in Prepare to preview their layers."; return }
        let thickness = material?.layerHeight ?? 0.05
        plateTask = Task {
            let worker = Task.detached(priority: .userInitiated) {
                try PlateSlice(objects: objects, thickness: thickness, supports: settings,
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
                    sliceSupportMesh = try await Task.detached(priority: .utility) { try plan.mesh() }.value
                    guard generation == token else { return }
                    // Pads and leaning supports can reach past the parts.
                    if let supports = sliceSupportMesh { contentRect = Self.plateFraction(footprint + [supports.bounds]) }
                }
                checkLayers(plate: result, revision: token)
                // A cut stays where it was across a re-slice; otherwise the whole plate shows.
                let top = max(result.count-1,0)
                layerIndex = cutActive ? min(layerIndex, top) : top
                if layerIndex >= top { cutActive = false }
                requestRender(); scheduleSettle()
            } catch {
                guard generation == token else { return }
                isOpening = false; plateError = error.localizedDescription
            }
        }
    }

    /// World XY boxes as fractions of the plate image: the image spans the plate, centred on the origin.
    private static func plateFraction(_ boxes: [Bounds]) -> CGRect? {
        guard !boxes.isEmpty else { return nil }
        let w = Double(BuildPlate.size.x), h = Double(BuildPlate.size.y)
        let x0 = boxes.map { Double($0.minimum.x) }.min()!, x1 = boxes.map { Double($0.maximum.x) }.max()!
        let y0 = boxes.map { Double($0.minimum.y) }.min()!, y1 = boxes.map { Double($0.maximum.y) }.max()!
        return CGRect(x: x0 / w + 0.5, y: y0 / h + 0.5, width: (x1 - x0) / w, height: (y1 - y0) / h)
    }

    func choose() -> Bool {
        let panel = NSOpenPanel(); panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: "pp1") ?? .data]
        panel.message = "Open a Photon P1 print file to inspect its layers. The file is not modified."
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        open(url); return true
    }

    func open(_ url: URL) {
        plateTask?.cancel(); plate = nil; plateRevision = nil; plateError = nil; contentRect = nil
        detailImage = nil; detailRect = nil; settledIndex = nil
        sliceSupportMesh = nil; estimatedVolume = nil; estimatedSeconds = nil
        checkTask?.cancel(); issues = []; warningLayers = [:]; currentIslandLocations = []; issueCount = 0; checkedLayers = 0; isChecking = false
        let revision = UUID(); generation = revision
        isOpening = true; file = nil; image = nil; renderedIndex = nil; litPixels = nil; thumbnail = nil
        name = url.lastPathComponent; sourceURL = url
        Task {
            do {
                let (file, preview) = try await Task.detached(priority: .userInitiated) { () -> (PP1File, Data?) in
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    let file = try PP1File(url: url)
                    return (file, file.previewNames.last.flatMap { try? file.preview($0) })
                }.value
                guard generation == revision else { return }
                estimatedVolume = file.summary?.volume; estimatedSeconds = file.summary?.printTime
                self.file = file; thumbnail = preview.flatMap(NSImage.init(data:)); isOpening = false
                checkLayers(file: file, revision: revision)
                layerIndex = max(file.layers.count-1,0); requestRender(); scheduleSettle()
            } catch {
                guard generation == revision else { return }
                isOpening = false; errorMessage = error.localizedDescription
            }
        }
    }

    func showIssue(_ issue:Issue) {
        NSApp.keyWindow?.makeFirstResponder(nil)
        layerIndex = min(max(issue.layer,0),max(layerCount-1,0))
        requestRender(); scheduleSettle()
    }
    func step(_ delta: Int) {
        guard layerCount > 0 else { return }
        setCut(min(max(layerIndex + delta, 0), layerCount - 1))
    }
    func keyStep(_ delta: Int) { step(delta); keyStepCount &+= 1 }
    /// Cuts at a layer; the top layer or nil means no cut.
    func setCut(_ layer: Int?) {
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
        return SIMD3(Float((location.x - 0.5) * Double(BuildPlate.size.x)), Float((location.y - 0.5) * Double(BuildPlate.size.y)),
                     Float((Double(layer) + 0.5) * plate.thickness - plate.lift))
    }
    /// The height a layer prints to, in mm above the plate. Nil for an opened file.
    func height(of layer: Int) -> Double? { plate.map { Double(layer + 1) * $0.thickness } }

    private func checkLayers(file: PP1File? = nil, plate: PlateSlice? = nil, revision: UUID) {
        isChecking = true
        checkTask = Task {
            let worker = Task.detached(priority: .utility) { [weak self] () throws -> ([Issue], Int, Double, [Int: Bool]) in
                let count = plate?.count ?? file?.layers.count ?? 0
                var issues: [Issue] = [], total = 0, volume = 0.0
                var warningLayers: [Int: Bool] = [:]
                var previous: LayerRaster?
                // An opened file has no parts to measure, so frame its slice on the pixels it lights.
                var lit: (x0: Int, y0: Int, x1: Int, y1: Int)?, litSize = (1, 1)
                for i in 0..<count {
                    try Task.checkCancellation()
                    var messages: [String] = []
                    var location: SIMD2<Double>?
                    do {
                        let raster: LayerRaster
                        if let plate { raster = try plate.layer(i) }
                        else if let file { raster = try file.layer(i).downsampled(factor: 8) }
                        else { throw CancellationError() }
                        messages = raster.basicIssues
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
                        let islands = try IslandAnalysis.inspect(raster, previous: previous)
                        if islands.count > 0 {
                            messages.append("\(islands.count) unsupported island region(s)")
                            if let region = islands.regions.max(by: { $0.pixels < $1.pixels }) {
                                location = SIMD2((Double(region.sampleX) + 0.5) / Double(raster.width),
                                                 (Double(region.sampleY) + 0.5) / Double(raster.height))
                            }
                        }
                        previous = raster
                        if let plate {
                            volume += PrintEstimate.millilitres(raster,pitchX: plate.raster.pitchX,pitchY: plate.raster.pitchY,thickness: plate.thickness)
                        }
                    } catch is CancellationError { throw CancellationError() }
                    catch { previous = nil; messages = ["Layer cannot be analyzed: " + error.localizedDescription] }
                    for message in messages {
                        total += 1
                        let issue = Issue(layer: i, message: message,
                                          location: message.contains("unsupported island") ? location : nil)
                        warningLayers[i] = (warningLayers[i] ?? false) || issue.isError
                        if issues.count < 200 { issues.append(issue) }
                    }
                    if i % 8 == 0 || i == count-1 {
                        let found = issues, foundCount = total, marks = warningLayers
                        let area = lit.map { CGRect(x: Double($0.x0) / Double(litSize.0), y: Double($0.y0) / Double(litSize.1),
                                                    width: Double($0.x1 - $0.x0 + 1) / Double(litSize.0),
                                                    height: Double($0.y1 - $0.y0 + 1) / Double(litSize.1)) }
                        Task { @MainActor [weak self] in
                            guard let self, self.generation == revision, self.isChecking, self.checkedLayers <= i+1 else { return }
                            if self.plate == nil, let area { self.contentRect = area }
                            self.checkedLayers = i+1
                            self.issues = found; self.issueCount = foundCount; self.warningLayers = marks
                        }
                    }
                }
                return (issues, total, volume, warningLayers)
            }
            do {
                let result = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                guard generation == revision else { return }
                issues = result.0; issueCount = result.1; warningLayers = result.3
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
                    let detail = sharp.flatMap(Self.opaqueImage)
                    return (Self.image(raster), raster.litPixels, raster.basicIssues, detail, detail == nil ? nil : area)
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
            let locations = islands.regions.map { SIMD2((Double($0.sampleX) + 0.5) / Double(raster.width),
                                                       (Double($0.sampleY) + 0.5) / Double(raster.height)) }
            try Task.checkCancellation()
            var detail: CGImage?
            if let area {
                guard let sharp = try Self.sharpLayer(index, area: area, plate: plate, full: full,
                                                      plateWidth: Double(plateSize.width), plateHeight: Double(plateSize.height)) else { return nil }
                if islands.count == 0 {
                    detail = Self.opaqueImage(sharp)
                } else {
                    // Islands were found on the coarse layer; carry them over so they stay red here too.
                    let columnMap = (0..<sharp.width).map { min(Int((area.minX + (Double($0) + 0.5) / Double(sharp.width) * area.width) * Double(raster.width)), raster.width - 1) }
                    var mask = [UInt8](repeating: 0, count: sharp.width * sharp.height)
                    for y in 0..<sharp.height {
                        let cy = min(Int((area.minY + (Double(y) + 0.5) / Double(sharp.height) * area.height) * Double(raster.height)), raster.height - 1)
                        let coarseRow = cy * raster.width, row = y * sharp.width
                        for x in 0..<sharp.width { mask[row + x] = islands.mask[coarseRow + columnMap[x]] }
                    }
                    detail = Self.image(sharp, islands: mask, opaque: true)
                }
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

struct PrintPreviewView: View {
    @ObservedObject var preview: PrintPreview
    @ObservedObject var workspace: Workspace
    enum Mode: String, CaseIterable {
        case split = "Split", slice = "Slice", model = "3D Slice"
        var icon: String {
            switch self {
            case .split: "rectangle.split.2x1"
            case .slice: "square.stack"
            case .model: "cube"
            }
        }
    }
    @State private var mode: Mode = .split
    @AppStorage("propertiesPanelWidth") private var sidebarWidth = 280.0
    @AppStorage("propertiesPanelVisible") private var sidebarVisible = true
    @State private var passedChecksExpanded = false
    @State private var focusedIssueID: String?
    @State private var showIssueLocations = true
    private struct ReviewIssue: Identifiable {
        let id: String
        let group: String
        let title: String
        let detail: String
        let isError: Bool
        var layer: Int?
        var location: SIMD2<Double>?
        var model: UUID?
        var needsPrepare = false
    }
    /// Prices you've entered yourself, per resin, in USD per 1 kg bottle. They win over the store prices.
    @AppStorage("resinPriceOverrides") private var priceOverridesJSON = "{}"
    @State private var priceText = ""
    @State private var editingPrice = false
    @State private var detailsExpanded = false
    @Environment(\.interfaceSize) private var interfaceSize

    var body: some View {
        HStack(spacing: 0) {
            DockedSidebar(width: $sidebarWidth, visible: $sidebarVisible, range: 240...360, defaultWidth: 280, trailing: false, title: "preview details", flushEdge: true) {
                details.frame(width: min(360, max(240, sidebarWidth)))
            }
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Group {
                    if mode == .split && preview.plate != nil {
                        HSplitView { modelView.background(SplitDoubleClickReset()); sliceView }
                    } else if mode == .model && preview.plate != nil { modelView }
                    else { sliceView }
                    }
                    // Floats over the views, like Prepare's controls, so the views run to the top.
                    .overlay(alignment: .top) { toolStrip }
                    LayerRail(preview: preview, marks: sliderMarks)
                }
                .overlay(alignment: .bottom) {
                    if let message = workspace.busyMessage {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Text(message).font(.caption)
                            if message.hasPrefix("Slicing") { Button("Cancel", action: workspace.cancelJob) }
                        }.padding(12).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)).padding(12)
                    }
                }
            }
        }
        .background(AppTheme.background)
        .onChange(of: preview.layerIndex) { _, layer in
            if reviewedModelID != nil { return }
            if let focusedIssueID, focusedIssueID != "layer-\(layer)",
               reviewIssues.first(where: { $0.id == focusedIssueID })?.layer != layer {
                self.focusedIssueID = nil
            }
        }
        .onChange(of: workspace.selection) { _, selected in
            if let reviewedModelID, !selected.contains(reviewedModelID) { focusedIssueID = nil }
        }
        .onChange(of: preview.isOpening) { _, opening in
            if opening { focusedIssueID = nil }
        }
        .alert("Print preview", isPresented: Binding(get: { preview.errorMessage != nil }, set: { if !$0 { preview.errorMessage = nil } })) {
            Button("OK") { preview.errorMessage = nil }
        } message: { Text(preview.errorMessage ?? "") }
    }

    /// Like Prepare's tool strip: view modes on the left, issue navigation and marks on the right.
    private var toolStrip: some View {
        HStack(spacing: 12) {
            HStack(spacing: 2) {
                ForEach(Mode.allCases, id: \.self) { option in
                    Button { mode = option } label: {
                        Image(systemName: option.icon).interfaceFont(13)
                            .frame(width: 27 + 2 * interfaceSize.extra, height: 24 + 2 * interfaceSize.extra)
                    }.buttonStyle(SurfaceButtonStyle(cornerRadius: 6, selected: mode == option)).help(option.rawValue)
                        .accessibilityLabel(option.rawValue)
                        .accessibilityAddTraits(mode == option ? .isSelected : [])
                }
            }.padding(2).background(AppTheme.panelBackground, in: RoundedRectangle(cornerRadius: 7))
            Spacer(minLength: 0)
            if !reviewIssues.isEmpty {
                HStack(spacing: 2) {
                    stripButton("chevron.up", "Previous issue") { navigateIssue(-1) }
                    stripButton("chevron.down", "Next issue") { navigateIssue(1) }
                }.padding(2).background(AppTheme.panelBackground, in: RoundedRectangle(cornerRadius: 7))
                Button { showIssueLocations.toggle() } label: {
                    Label("Issue marks", systemImage: showIssueLocations ? "eye" : "eye.slash").interfaceFont(12)
                        .padding(.horizontal, 8).frame(height: 24 + 2 * interfaceSize.extra)
                }
                .buttonStyle(SurfaceButtonStyle(cornerRadius: 6, selected: showIssueLocations))
                .help(showIssueLocations ? "Hide issue marks on the slice" : "Show issue marks on the slice")
                .accessibilityValue(showIssueLocations ? "Shown" : "Hidden")
                .padding(2).background(AppTheme.panelBackground, in: RoundedRectangle(cornerRadius: 7))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 40 + 2 * interfaceSize.extra)
    }
    private func stripButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).interfaceFont(12)
                .frame(width: 27 + 2 * interfaceSize.extra, height: 24 + 2 * interfaceSize.extra)
        }.buttonStyle(SurfaceButtonStyle(cornerRadius: 6)).help(help).accessibilityLabel(help)
    }

    private var reviewedModelID: UUID? {
        reviewIssues.first { $0.id == focusedIssueID }?.model
    }
    private var modelView: some View {
        MetalViewport(workspace: workspace, clipHeight: preview.cutHeight,
                      sectionImage: preview.image, previewSupports: preview.sliceSupportMesh,
                      previewLift: Float(preview.plate?.lift ?? 0),
                      reviewedObjects: reviewedModelID.map { Set([$0]) } ?? [])
            .frame(minWidth: 180,minHeight: 200)

    }
    /// Where the whole slice image sits so that what's on the plate fills the view, with some room around it.
    private struct SliceFrame {
        let size: CGSize, origin: CGPoint
        /// A point given as fractions of the image, x across and y by row (row 0 at the bottom on screen).
        func point(_ location: SIMD2<Double>) -> CGPoint {
            CGPoint(x: origin.x + location.x * size.width, y: origin.y + (1 - location.y) * size.height)
        }
        var center: CGPoint { CGPoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2) }
    }
    private func sliceFrame(in view: CGSize) -> SliceFrame {
        let plate = preview.aspect, inset: CGFloat = 12
        let room = CGSize(width: max(1, view.width - 2 * inset), height: max(1, view.height - 2 * inset))
        var crop = CGRect(x: 0, y: 0, width: 1, height: 1) // fractions of the image, y down as shown
        if let content = preview.contentRect {
            let shown = CGRect(x: content.minX, y: 1 - content.maxY, width: content.width, height: content.height)
            let margin = max(4, max(shown.width * plate.width, shown.height * plate.height) * 0.12) // mm
            let padded = shown.insetBy(dx: -margin / plate.width, dy: -margin / plate.height)
                .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            if !padded.isNull, padded.width > 0.005, padded.height > 0.005 { crop = padded }
        }
        let scale = min(room.width / (crop.width * plate.width), room.height / (crop.height * plate.height)) // points per mm
        let size = CGSize(width: plate.width * scale, height: plate.height * scale)
        return SliceFrame(size: size, origin: CGPoint(x: view.width / 2 - crop.midX * size.width,
                                                      y: view.height / 2 - crop.midY * size.height))
    }
    private var sliceView: some View {
        ZStack {
            Color.black
            if let image = preview.image {
                GeometryReader { geometry in
                    let frame = sliceFrame(in: geometry.size)
                    Image(decorative:image,scale:1).resizable().interpolation(.none)
                        .frame(width: frame.size.width, height: frame.size.height)
                        .scaleEffect(x:1,y:-1).position(frame.center)
                    if let detail = preview.detailImage, let area = preview.detailRect {
                        Image(decorative: detail, scale: 1).resizable().interpolation(.medium)
                            .frame(width: area.width * frame.size.width, height: area.height * frame.size.height)
                            .scaleEffect(x:1,y:-1)
                            .position(x: frame.origin.x + area.midX * frame.size.width,
                                      y: frame.origin.y + (1 - area.midY) * frame.size.height)
                    }
                    if preview.renderedIndex == preview.layerIndex,
                       preview.currentIssues.contains(where: { $0.contains("screen edge") }) {
                        Rectangle().stroke(AppTheme.warning,lineWidth:1.5)
                            .frame(width: frame.size.width, height: frame.size.height).position(frame.center)
                            .allowsHitTesting(false)
                    }
                    if showIssueLocations, preview.renderedIndex == preview.layerIndex {
                        Canvas { context, _ in
                            var crosses = Path()
                            for location in currentLayerLocations {
                                let p = frame.point(location)
                                crosses.move(to: CGPoint(x: p.x - 4, y: p.y - 4))
                                crosses.addLine(to: CGPoint(x: p.x + 4, y: p.y + 4))
                                crosses.move(to: CGPoint(x: p.x - 4, y: p.y + 4))
                                crosses.addLine(to: CGPoint(x: p.x + 4, y: p.y - 4))
                            }
                            context.stroke(crosses, with: .color(.black), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                            context.stroke(crosses, with: .color(.yellow), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                        }.allowsHitTesting(false).accessibilityHidden(true)
                    }
                }.clipped()
            } else if preview.isOpening || preview.layerCount>0 { ProgressView("Slicing plate…") }
            else {
                Text(preview.plateError ?? preview.currentIssues.first ?? "Add models in Prepare to preview layers.")
                    .foregroundStyle(preview.plateError != nil || preview.currentIssues.contains(where: { $0.contains("cannot") }) ? Color.red:AppTheme.secondaryLabel).padding()
            }
        }.background(Color.black)
        .frame(minWidth:180,minHeight:200)
        .modifier(LayerScroll(preview: preview))
        .environment(\.colorScheme, .dark)
    }
    private func jumpToIssue(_ issue:PrintPreview.Issue) {
        if mode == .model { mode = preview.plate == nil ? .slice:.split }
        preview.showIssue(issue)
    }

    /// Flat like Prepare's Objects panel: small headers, plain rows. What you act on comes first.
    private var details: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if preview.file != nil {
                    header("PRINT FILE")
                    VStack(alignment: .leading, spacing: 8) {
                        Text(preview.name).interfaceFont(13, weight: .medium).lineLimit(2)
                        if let thumbnail = preview.thumbnail {
                            Image(nsImage: thumbnail).resizable().aspectRatio(contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }.padding(.horizontal, 12).padding(.bottom, 6)
                }
                header("ESTIMATE")
                estimateMetrics.padding(.horizontal, 12)
                header(reviewIssues.isEmpty ? "ISSUES" : "ISSUES · \(reviewIssues.count)")
                issueSection
                if preview.layerCount > 0 {
                    header("LAYER \((preview.layerIndex + 1).formatted())")
                    layerRows.padding(.horizontal, 12)
                }
                if let file = preview.file {
                    disclosure("Job and screen details", isExpanded: $detailsExpanded).padding(.top, 14)
                    if detailsExpanded {
                        VStack(alignment: .leading, spacing: 7) {
                            if let resin = file.activeResin { row("Resin", resin.split(separator: "@").dropFirst().joined(separator: " · ")) }
                            row("Layers", file.layers.count.formatted())
                            if let last = file.layers.last { row("Height", "\((last.height + last.thickness).formatted(.number.precision(.fractionLength(2)))) mm") }
                            if let summary = file.summary {
                                row("Print time", Duration.seconds(summary.printTime).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))
                                row("Volume", "\(summary.volume.formatted(.number.precision(.fractionLength(1)))) mL")
                            }
                            if let version = file.softwareVersion { row("Exported by", "Workshop \(version.prefix(5))") }
                            row("Resolution", "\(file.machine.resolutionX) × \(file.machine.resolutionY)")
                            row("Pixel", "\(file.machine.pixelX.formatted(.number.precision(.fractionLength(1)))) × \(file.machine.pixelY.formatted(.number.precision(.fractionLength(1)))) µm")
                            Text("Raw LCD image as stored in the file, before the printer's \(Int(file.machine.rotateZ))° rotation. The Y pixel size is as declared and not yet physically verified.")
                                .interfaceFont(11).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }.padding(.horizontal, 12).padding(.top, 4)
                    }
                }
            }.interfaceFont(12).tint(.primary).padding(.bottom, 14)
        }
    }

    /// Time, resin and cost side by side. Cost opens a small field for the resin price.
    /// The resin being priced: the plate's chosen resin, or the one recorded in an opened print file.
    private var pricedResin: String? {
        if let file = preview.file {
            return workspace.materials.first { $0.id == file.activeResin }?.resin
        }
        return workspace.material?.resin
    }
    private var priceOverrides: [String: Double] {
        (try? JSONDecoder().decode([String: Double].self, from: Data(priceOverridesJSON.utf8))) ?? [:]
    }
    private func setOverride(_ price: Double?, for resin: String) {
        var all = priceOverrides
        all[resin] = price
        priceOverridesJSON = (try? String(data: JSONEncoder().encode(all), encoding: .utf8)) ?? "{}"
    }
    /// USD per 1 kg bottle: yours if you've set one, otherwise Anycubic's store price.
    private var pricePerKilogram: Double? {
        guard let resin = pricedResin else { return nil }
        return priceOverrides[resin] ?? ResinPrices.perKilogram[resin]
    }

    /// Time, resin and cost side by side. Cost uses the resin's store price; click it to correct the price.
    private var estimateMetrics: some View {
        let time = preview.estimatedSeconds.map { seconds -> String in
            let minutes = max(0, Int((seconds / 60).rounded()))
            return "\(minutes / 60)h \(String(format: "%02d", minutes % 60))m"
        }
        let resin = preview.estimatedVolume.map { "\($0.formatted(.number.precision(.fractionLength($0 < 10 ? 2 : $0 < 100 ? 1 : 0)))) mL" }
        let cost = preview.estimatedVolume.flatMap { volume in pricePerKilogram.flatMap { PrintEstimate.cost(millilitres: volume, pricePerKilogram: $0) } }
        let costText = cost.map { $0.formatted(.currency(code: "USD")) }
            ?? (pricedResin == nil ? "No resin" : preview.estimatedVolume == nil ? "–" : "Set price")
        return HStack(spacing: 1) {
            metric("Time", time ?? (preview.isChecking ? "…" : "–"))
            metric("Resin", resin ?? (preview.isChecking ? "…" : "–"))
            Button {
                priceText = pricePerKilogram.map { $0.formatted(.number.precision(.fractionLength(2))) } ?? ""
                editingPrice = true
            } label: {
                metric("Cost", costText, dim: cost == nil)
            }
            .buttonStyle(.plain)
            .disabled(pricedResin == nil)
            .help(pricedResin == nil ? "Choose a resin to see the cost." : "Cost of the resin used, from the price of a 1 kg bottle. Click to correct the price.")
            .popover(isPresented: $editingPrice, arrowEdge: .bottom) { pricePopover }
        }
        .background(AppTheme.propertySeparator)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    @ViewBuilder private var pricePopover: some View {
        if let resin = pricedResin {
            let store = ResinPrices.perKilogram[resin]
            let mine = priceOverrides[resin]
            VStack(alignment: .leading, spacing: 8) {
                Text(resin).interfaceFont(12, weight: .medium)
                HStack(spacing: 6) {
                    Text("$").interfaceFont(12).foregroundStyle(.secondary)
                    TextField("Price", text: $priceText)
                        .textFieldStyle(.plain).padding(.horizontal, 8).frame(width: 80, height: 26)
                        .modifier(PanelInputSurface())
                        .onSubmit {
                            if let value = Double(priceText.filter { $0.isNumber || $0 == "." }), value > 0 {
                                setOverride(value == store ? nil : value, for: resin)
                            }
                            editingPrice = false
                        }
                    Text("per 1 kg bottle").interfaceFont(12).foregroundStyle(.secondary)
                }
                Group {
                    if mine != nil {
                        HStack(spacing: 8) {
                            Text("Your price.")
                            if let store {
                                Button("Use store price (\(store.formatted(.currency(code: "USD"))))") {
                                    setOverride(nil, for: resin); priceText = store.formatted(.number.precision(.fractionLength(2)))
                                }.buttonStyle(.link)
                            }
                        }
                    } else if store != nil {
                        Text("Anycubic store price, checked \(ResinPrices.checked).")
                    } else {
                        Text("No store price for this resin. Enter what you paid.")
                    }
                }.interfaceFont(11).foregroundStyle(.secondary)
                Text("Assumes \(ResinPrices.density.formatted()) g/mL. Time is approximate: volume and preset motion timing, without warmup and handling.")
                    .interfaceFont(11).foregroundStyle(.tertiary).frame(width: 230, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }.padding(12).background(AppTheme.panelBackground)
        }
    }
    private func metric(_ label: String, _ value: String, dim: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).interfaceFont(10).foregroundStyle(.secondary)
            Text(value).interfaceFont(13).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(dim ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
        }
        .padding(.horizontal, 8).padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.panelBackground)
    }

    @ViewBuilder private var layerRows: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let file = preview.file {
                let layer = file.layers[preview.layerIndex]
                row("Z", "\(layer.height.formatted(.number.precision(.fractionLength(2)))) mm")
                row("Thickness", "\(layer.thickness.formatted(.number.precision(.fractionLength(3)))) mm")
                row("Exposure", "\(layer.exposure.formatted()) s")
                row("Lift", "\(layer.liftHeight.formatted()) mm @ \(layer.liftSpeed.formatted())")
                if let lit = preview.litPixels, preview.renderedIndex == preview.layerIndex {
                    let area = Double(lit) * file.machine.pixelX * file.machine.pixelY / 1_000_000
                    row("Exposed area", "\(area.formatted(.number.precision(.fractionLength(1)))) mm²")
                }
            } else if let plate = preview.plate {
                row("Z", "\((Double(preview.layerIndex + 1) * plate.thickness).formatted(.number.precision(.fractionLength(2)))) mm")
                row("Layer height", "\(plate.thickness.formatted()) mm")
                row("Layers", plate.count.formatted())
            }
        }
    }

    private func header(_ title: String) -> some View {
        Text(title).font(.caption.bold()).tracking(1.5).foregroundStyle(.secondary)
            .padding(.horizontal, 12).padding(.top, 16).padding(.bottom, 8)
    }
    private func disclosure(_ title: String, isExpanded: Binding<Bool>) -> some View {
        Button { isExpanded.wrappedValue.toggle() } label: {
            HStack(spacing: 5) {
                Text(title)
                Image(systemName: "chevron.down").interfaceFont(9, weight: .semibold)
                    .rotationEffect(.degrees(isExpanded.wrappedValue ? 0 : -90))
                Spacer(minLength: 0)
            }.interfaceFont(11).foregroundStyle(.secondary).contentShape(Rectangle())
        }.buttonStyle(.plain).padding(.horizontal, 12)
    }

    private var reviewIssues: [ReviewIssue] {
        var result: [ReviewIssue] = []
        if preview.file == nil {
            if !workspace.visibleObjects.isEmpty, let error = preview.plateError {
                result.append(ReviewIssue(id: "plate-setup", group: "Plate", title: "Cannot slice this plate",
                                          detail: error + " Review in Prepare.", isError: true, needsPrepare: true))
            }
            for object in workspace.visibleObjects {
                var physical = object; physical.transform.position.z += Float(SupportScene.lift(for: object, defaults: nil))
                let outside = !BuildPlate.contains(physical.worldBounds)
                let report = workspace.inspections[object.mesh.id]
                let checkMessage = workspace.inspectionMessages[object.mesh.id]
                let checkFailed = report == nil && checkMessage != nil && checkMessage != "Checking mesh…"
                if outside || report?.hasEdgeIssues == true || checkFailed {
                    let details = report.map {
                        "\($0.boundaryEdges) open edges · \($0.nonManifoldEdges) non-manifold · \($0.inconsistentEdges) winding conflicts"
                    } ?? checkMessage ?? "Mesh checks pending"
                    result.append(ReviewIssue(id: "model-\(object.id)", group: "Models",
                                              title: outside ? "Outside build volume" : (checkFailed ? "Mesh check failed" : "Mesh needs review"),
                                              detail: object.name + " · " + details, isError: outside || checkFailed, model: object.id))
                }
            }
        }
        result += layerIssueGroups.map { group in
            ReviewIssue(id: group.id, group: "Layers", title: "Layer \(group.layer + 1)",
                        detail: group.summary, isError: group.isError, layer: group.layer)
        }
        return result
    }

    private var layerIssueGroups: [LayerIssueGroup] {
        var findings: [LayerIssueGroup.Finding] = []
        if let plate = preview.plate, let diagnostics = plate.supports?.diagnostics {
            for (points, title, isError) in [(diagnostics.unresolvedPoints, "Unattached start", true),
                                              (diagnostics.unresolvedSurfacePoints, "Unreached surface", false)] {
                for point in points {
                    let layer = min(max(Int(floor((point.z + plate.lift) / plate.thickness)), 0), plate.count - 1)
                    findings.append(.init(layer: layer, message: title, isError: isError,
                                          location: SIMD2((point.x + 111.5) / 223, (point.y + 63) / 126)))
                }
            }
        }
        var layers = preview.issues
        if preview.renderedIndex == preview.layerIndex {
            for message in preview.currentIssues {
                let title = message.replacingOccurrences(of: ", highlighted red", with: "")
                let issue = PrintPreview.Issue(layer: preview.layerIndex, message: title)
                if !layers.contains(where: { $0.id == issue.id }) { layers.append(issue) }
            }
        }
        findings += layers.map { .init(layer: $0.layer, message: $0.message, isError: $0.isError, location: $0.location) }
        let described = Set(layers.map(\.layer))
        for (layer, error) in preview.warningLayers where !described.contains(layer) {
            findings.append(.init(layer: layer, message: error ? "Layer needs review" : "Layer warning", isError: error))
        }
        return LayerIssueGroup.grouped(findings)
    }
    private var currentLayerLocations: [SIMD2<Double>] {
        let reported = layerIssueGroups.first { $0.layer == preview.layerIndex }?.locations ?? []
        return Array(Set(reported + preview.currentIslandLocations)).filter {
            (0...1).contains($0.x) && (0...1).contains($0.y)
        }
    }

    private var sliderMarks: [Int: Bool] {
        var marks = preview.warningLayers
        for issue in reviewIssues {
            if let layer = issue.layer { marks[layer] = (marks[layer] ?? false) || issue.isError }
        }
        return marks
    }

    private var issueSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            let items = reviewIssues
            let checkingMeshes = preview.file == nil && workspace.visibleObjects.contains {
                workspace.inspections[$0.mesh.id] == nil &&
                (workspace.inspectionMessages[$0.mesh.id] == nil || workspace.inspectionMessages[$0.mesh.id] == "Checking mesh…")
            }
            let checking = preview.isOpening || preview.isChecking || checkingMeshes
            if checking {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(preview.isOpening ? "Slicing plate…" : "Checking models and layers…")
                        .interfaceFont(11).foregroundStyle(.secondary)
                }
            }
            if items.isEmpty && !checking {
                if preview.checkedLayers > 0 {
                    Label("No issues detected", systemImage: "checkmark.circle").foregroundStyle(.green)
                } else {
                    Text("Checks appear after slicing.").interfaceFont(11).foregroundStyle(.secondary)
                }
            } else if !items.isEmpty {
                ForEach(["Plate", "Models", "Layers"], id: \.self) { group in
                    let grouped = items.filter { $0.group == group }
                    if !grouped.isEmpty {
                        Text(group).interfaceFont(11, weight: .semibold).foregroundStyle(.secondary)
                        LazyVStack(spacing: 2) {
                            ForEach(grouped) { issue in
                                PreviewIssueRow(title: issue.title, detail: issue.detail, isError: issue.isError,
                                                selected: focusedIssueID == issue.id) { activate(issue) }
                            }
                        }
                    }
                }
            }
            if preview.issueCount > preview.issues.count {
                Text("Detailed scan messages are limited to 200; all affected layers remain listed and marked on the slider.")
                    .interfaceFont(11).foregroundStyle(.secondary)
            }
            disclosure("Passed checks", isExpanded: $passedChecksExpanded).padding(.horizontal, -12)
            if passedChecksExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    if preview.file == nil {
                        ForEach(workspace.visibleObjects.filter {
                            var physical = $0
                            physical.transform.position.z += Float(SupportScene.lift(for: $0, defaults: nil))
                            return workspace.inspections[$0.mesh.id]?.hasEdgeIssues == false && BuildPlate.contains(physical.worldBounds)
                        }) { object in
                            Label(object.name + " · Mesh checks", systemImage: "checkmark.circle")
                        }
                    }
                    if let d = preview.plate?.supports?.diagnostics, d.unresolvedStarts == 0 && d.unresolvedSurfaceRegions == 0 {
                        Label("Sampled support coverage", systemImage: "checkmark.circle")
                    }
                    if !preview.isChecking, preview.checkedLayers > 0, preview.issueCount == 0 {
                        Label("\(preview.checkedLayers) layers checked", systemImage: "checkmark.circle")
                    }
                }.interfaceFont(11).foregroundStyle(.green)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text("Checks cover mesh edges, sampled support reach and layer islands. Thin features, resin traps and printing forces still need review.")
                .interfaceFont(11).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
        }.padding(.horizontal, 12)
    }

    private func activate(_ issue: ReviewIssue) {
        NSApp.keyWindow?.makeFirstResponder(nil)
        focusedIssueID = issue.id
        if issue.needsPrepare {
            sidebarVisible = true
            workspace.tab = .prepare
            return
        }
        if let model = issue.model, let object = workspace.objects.first(where: { $0.id == model }) {
            workspace.select(model)
            if preview.plate == nil { workspace.tab = .prepare }
            else {
                mode = .model
                preview.layerIndex = max(preview.layerCount - 1, 0)
            }
            workspace.cameraCommand = .init(action: .frame(workspace.displayObjects.first(where: { $0.id == model })?.worldBounds ?? object.worldBounds))
            return
        }
        guard let layer = issue.layer else { return }
        jumpToIssue(.init(layer: layer, message: issue.title, location: issue.location))

    }

    private func navigateIssue(_ direction: Int) {
        let items = reviewIssues.sorted { ($0.layer ?? -1, $0.id) < ($1.layer ?? -1, $1.id) }
        guard !items.isEmpty else { return }
        if let index = items.firstIndex(where: { $0.id == focusedIssueID }) {
            activate(items[(index + direction + items.count) % items.count])
        } else if direction > 0 {
            activate(items.first(where: { ($0.layer ?? -1) > preview.layerIndex }) ?? items[0])
        } else {
            activate(items.last(where: { ($0.layer ?? -1) < preview.layerIndex }) ?? items[items.count-1])
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        LabeledContent(label, value: value).interfaceFont(12).monospacedDigit()
    }
}

/// Full-width issue targets share feedback across layer and support diagnostics.
private struct PreviewIssueRow: View {
    let title: String
    let detail: String
    let isError: Bool
    var selected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(isError ? Color.red : AppTheme.warning)
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).interfaceFont(12, weight: .medium)
                        .foregroundStyle(isError ? Color.red : AppTheme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(detail).interfaceFont(11).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").interfaceFont(11, weight: .semibold)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 8).padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 7))
        }
        // Flat rows like Prepare's lists; the selected one gets the row selection grey.
        .buttonStyle(SurfaceButtonStyle(cornerRadius: 7, selected: selected))
        .padding(.horizontal, -8)
        .accessibilityLabel(title + ", " + detail)
        .accessibilityHint("Review this issue")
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

/// The layer slider, standing up like the print: higher layers are higher. Issue marks sit beside the track,
/// and the label riding the handle shows the layer number; click it to type a layer.
struct LayerRail: View {
    @ObservedObject var preview: PrintPreview
    let marks: [Int: Bool]
    @Environment(\.interfaceAccent) private var accent
    @Environment(\.interfaceSize) private var interfaceSize
    @State private var typing = false
    @State private var typed = ""
    private let inset: CGFloat = 9

    var body: some View {
        let count = preview.layerCount
        VStack(spacing: 6) {
            stepButton("chevron.up", "Next layer") { preview.step(1) }.configuredShortcut(.nextLayer)
            GeometryReader { geometry in
                let span = max(geometry.size.height - 2 * inset, 1)
                let fraction = count > 1 ? CGFloat(preview.layerIndex) / CGFloat(count - 1) : 0
                let y = inset + (1 - fraction) * span
                let x = geometry.size.width / 2
                ZStack(alignment: .topLeading) {
                    Capsule().fill(AppTheme.controlBackground)
                        .frame(width: 4, height: span).position(x: x, y: inset + span / 2)
                    Capsule().fill(AppTheme.accentColor(accent))
                        .frame(width: 4, height: max(0, inset + span - y)).position(x: x, y: (y + inset + span) / 2)
                    Canvas { context, _ in
                        for (layer, error) in marks where count > 1 {
                            let my = inset + (1 - CGFloat(layer) / CGFloat(count - 1)) * span
                            context.fill(Path(CGRect(x: x - 11, y: my - 1, width: 6, height: 2)),
                                         with: .color(error ? .red : AppTheme.warning))
                        }
                    }.allowsHitTesting(false)
                    Circle().fill(Color(white: 0.95)).frame(width: 14, height: 14).position(x: x, y: y)
                    if count > 0 { chip.fixedSize().frame(width: 0, height: 0, alignment: .trailing).position(x: -6, y: y) }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    guard count > 1 else { return }
                    let f = 1 - min(max((value.location.y - inset) / span, 0), 1)
                    preview.layerIndex = Int((f * CGFloat(count - 1)).rounded())
                })
            }
            stepButton("chevron.down", "Previous layer") { preview.step(-1) }.configuredShortcut(.previousLayer)
        }
        .padding(.vertical, 8)
        .frame(width: 40)
        .background(AppTheme.background)
        .disabled(count == 0)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Layer")
        .accessibilityValue("\(preview.layerIndex + 1) of \(count)")
        .accessibilityAdjustableAction { direction in
            preview.step(direction == .increment ? 1 : -1)
        }
    }

    private var chip: some View {
        Button { typed = "\(preview.layerIndex + 1)"; typing = true } label: {
            Text((preview.layerIndex + 1).formatted())
            .interfaceFont(11.5).monospacedDigit()
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(AppTheme.panelBackground, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .help("Click to go to a layer")
        .popover(isPresented: $typing, arrowEdge: .leading) {
            HStack(spacing: 6) {
                Text("Layer").interfaceFont(12)
                TextField("Layer", text: $typed)
                    .textFieldStyle(.plain).padding(.horizontal, 8).frame(width: 70, height: 26)
                    .modifier(PanelInputSurface())
                    .onSubmit {
                        if let n = Int(typed.filter(\.isNumber)) {
                            preview.layerIndex = min(max(n - 1, 0), max(preview.layerCount - 1, 0))
                        }
                        typing = false
                    }
                Text("/ \(preview.layerCount.formatted())").interfaceFont(12).foregroundStyle(.secondary)
            }.padding(10).background(AppTheme.panelBackground)
        }
    }

    private func stepButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).interfaceFont(12).frame(width: 28, height: 22)
        }.buttonStyle(SurfaceButtonStyle(cornerRadius: 6)).help(help).accessibilityLabel(help)
    }
}

struct PrintPreviewCommands: Commands {
    let preview: PrintPreview
    let workspace: Workspace
    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Open Print File…") { if preview.choose() { workspace.showExternalPrint = true; workspace.tab = .preview } }
                .configuredShortcut(.openPrint)
        }
    }
}

/// Double-clicking the split line between the 3D view and the slice splits them evenly. The split itself stays the
/// system one: a SwiftUI-drawn split here stopped the whole Preview page from taking clicks.
private struct SplitDoubleClickReset: NSViewRepresentable {
    func makeNSView(context: Context) -> Finder { Finder() }
    func updateNSView(_ view: Finder, context: Context) {}

    final class Finder: NSView {
        private weak var split: NSSplitView?
        private var recognizer: NSClickGestureRecognizer?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in self?.attach() }
        }
        private func attach() {
            var view = superview
            while let current = view, !(current is NSSplitView) { view = current.superview }
            guard let found = view as? NSSplitView, found !== split else { return }
            if let recognizer { split?.removeGestureRecognizer(recognizer) }
            let click = NSClickGestureRecognizer(target: self, action: #selector(doubleClicked(_:)))
            click.numberOfClicksRequired = 2
            click.delaysPrimaryMouseButtonEvents = false
            found.addGestureRecognizer(click)
            split = found; recognizer = click
        }
        @objc private func doubleClicked(_ gesture: NSClickGestureRecognizer) {
            guard let split, split.arrangedSubviews.count == 2 else { return }
            let x = gesture.location(in: split).x, first = split.arrangedSubviews[0].frame
            guard abs(x - first.maxX - split.dividerThickness / 2) <= 4 else { return } // On the line only.
            // Resize, lay out and redraw the 3D view in one screen update; otherwise its old picture shows
            // stretched to the new size for a frame.
            CATransaction.begin(); CATransaction.setDisableActions(true)
            split.setPosition(((split.bounds.width - split.dividerThickness) / 2).rounded(), ofDividerAt: 0)
            split.layoutSubtreeIfNeeded()
            Self.metalViews(in: split).forEach { $0.draw() }
            CATransaction.commit()
        }
        private static func metalViews(in view: NSView) -> [MTKView] {
            (view as? MTKView).map { [$0] } ?? view.subviews.flatMap(metalViews)
        }
    }
}
