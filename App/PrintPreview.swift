import SwiftUI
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

    private var plateRevision: UUID?
    private var plateTask: Task<Void, Never>?
    var layerCount: Int { plate?.count ?? file?.layers.count ?? 0 }
    var aspect: CGSize { if let file { return CGSize(width: file.machine.printSize.x, height: file.machine.printSize.y) }; return CGSize(width: 223, height: 126) }

    @Published private(set) var name = ""
    @Published private(set) var sourceURL: URL?
    @Published private(set) var thumbnail: NSImage?
    @Published var layerIndex = 0 { didSet { if layerIndex != oldValue { requestRender() } } }
    @Published private(set) var image: CGImage?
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
    private(set) var currentIslandLocation: SIMD2<Double>?
    @Published private(set) var issueCount = 0
    @Published private(set) var checkedLayers = 0
    @Published private(set) var isChecking = false
    private var checkTask: Task<Void, Never>?
    private var rendering = false
    private var generation = UUID()

    func slicePlate(objects: [SceneObject], material: MaterialProfile?, settings: SLASupports.Settings?, revision: UUID) {
        guard plateRevision != revision || (plate == nil && !isOpening) else { return }
        plateTask?.cancel(); checkTask?.cancel(); plateRevision = revision
        generation = UUID(); let token = generation
        plate = nil; file = nil; image = nil; sourceURL = nil; thumbnail = nil; plateError = nil
        estimatedVolume = nil; estimatedSeconds = nil; sliceSupportMesh = nil
        renderedIndex = nil; currentIssues = []; issues = []; warningLayers = [:]; currentIslandLocation = nil; issueCount = 0; checkedLayers = 0; isChecking = false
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
                estimatedSeconds = PrintEstimate.seconds(layers: result.count, material: material)
                if let plan = result.supports {
                    sliceSupportMesh = try await Task.detached(priority: .utility) { try plan.mesh() }.value
                    guard generation == token else { return }
                }
                checkLayers(plate: result, revision: token)
                layerIndex = max(result.count-1,0); requestRender()
            } catch {
                guard generation == token else { return }
                isOpening = false; plateError = error.localizedDescription
            }
        }
    }

    func choose() -> Bool {
        let panel = NSOpenPanel(); panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: "pp1") ?? .data]
        panel.message = "Open a Photon P1 print file to inspect its layers. The file is not modified."
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        open(url); return true
    }

    func open(_ url: URL) {
        plateTask?.cancel(); plate = nil; plateRevision = nil; plateError = nil
        sliceSupportMesh = nil; estimatedVolume = nil; estimatedSeconds = nil
        checkTask?.cancel(); issues = []; warningLayers = [:]; currentIslandLocation = nil; issueCount = 0; checkedLayers = 0; isChecking = false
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
                layerIndex = max(file.layers.count-1,0); requestRender()
            } catch {
                guard generation == revision else { return }
                isOpening = false; errorMessage = error.localizedDescription
            }
        }
    }

    func showIssue(_ issue:Issue) {
        NSApp.keyWindow?.makeFirstResponder(nil)
        layerIndex = min(max(issue.layer,0),max(layerCount-1,0))
        requestRender()
    }
    func step(_ delta: Int) {
        guard layerCount > 0 else { return }
        layerIndex = min(max(layerIndex + delta, 0), layerCount - 1)
    }

    private func checkLayers(file: PP1File? = nil, plate: PlateSlice? = nil, revision: UUID) {
        isChecking = true
        checkTask = Task {
            let worker = Task.detached(priority: .utility) { [weak self] () throws -> ([Issue], Int, Double, [Int: Bool]) in
                let count = plate?.count ?? file?.layers.count ?? 0
                var issues: [Issue] = [], total = 0, volume = 0.0
                var warningLayers: [Int: Bool] = [:]
                var previous: LayerRaster?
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
                        Task { @MainActor [weak self] in
                            guard let self, self.generation == revision, self.isChecking, self.checkedLayers <= i+1 else { return }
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

    private func requestRender() {
        guard !rendering, layerCount > 0, (0..<layerCount).contains(layerIndex) else { return }
        let file = file, plate = plate
        rendering = true
        let index = layerIndex, revision = generation
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<(CGImage?, Int, [String], SIMD2<Double>?), Error> in
                Result {
                    let raster: LayerRaster
                    if let plate { raster = try plate.layer(index) }
                    else if let file { raster = try file.layer(index).downsampled(factor: 8) }
                    else { throw CancellationError() }
                    let previous: LayerRaster?
                    if index == 0 { previous = nil }
                    else if let plate { previous = try plate.layer(index-1) }
                    else if let file { previous = try file.layer(index-1).downsampled(factor: 8) }
                    else { previous = nil }
                    let islands = try IslandAnalysis.inspect(raster, previous: previous)
                    let warnings = raster.basicIssues + (islands.count > 0 ? ["\(islands.count) unsupported island region(s), highlighted red"] : [])
                    let region = islands.regions.max { $0.pixels < $1.pixels }
                    let location = region.map { SIMD2((Double($0.sampleX) + 0.5) / Double(raster.width),
                                                      (Double($0.sampleY) + 0.5) / Double(raster.height)) }
                    return (Self.image(raster, islands:islands.mask),raster.litPixels,warnings,location)
                }
            }.value
            rendering = false
            guard generation == revision else { requestRender(); return }
            switch result {
            case .success(let (image,lit,warnings,location)):
                guard layerIndex == index else { requestRender(); return }
                currentIslandLocation = location
                self.image = image; litPixels = lit; renderedIndex = index; currentIssues = warnings
            case .failure(let error):
                image = nil; currentIslandLocation = nil; renderedIndex = index
                currentIssues = ["Layer cannot be analyzed: "+error.localizedDescription]
                errorMessage = error.localizedDescription
            }
            if layerIndex != index { requestRender() } // Catch up with the latest scrub position.
        }
    }

    nonisolated private static func image(_ raster: LayerRaster, islands: [UInt8]) -> CGImage? {
        var pixels = [UInt8](repeating: 0,count: raster.pixels.count*4)
        for i in raster.pixels.indices {
            let value = raster.pixels[i]
            let red = !islands.isEmpty && islands[i] > 0 && value > 0
            pixels[i*4] = red ? 255 : value; pixels[i*4+1] = red ? 45 : value
            pixels[i*4+2] = red ? 55 : value; pixels[i*4+3] = value > 0 ? 255 : 0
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
    @State private var marker: IssueMarker?
    private struct IssueMarker: Identifiable {
        let id = UUID()
        let layer: Int
        let location: SIMD2<Double>
        let isError: Bool
    }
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
    @AppStorage("resinPricePerLitre") private var pricePerLitre: Double = 0
    private let accent = AppTheme.accent

    var body: some View {
        HStack(spacing: 0) {
            if sidebarVisible {
                details.frame(width: min(360, max(240, sidebarWidth)))
                SidebarResizeHandle(width: $sidebarWidth, range: 240...360, trailing: false, label: "Resize preview details")
            }
            VStack(spacing: 0) {
                Group {
                if mode == .split && preview.plate != nil {
                    HSplitView { modelView; sliceView }
                } else if mode == .model && preview.plate != nil { modelView }
                else { sliceView }
                }
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 8) {
                        Button { sidebarVisible.toggle() } label: { Image(systemName: "sidebar.left").frame(width: 30, height: 30) }
                            .buttonStyle(SurfaceButtonStyle(background: AppTheme.panelBackground))
                            .help(sidebarVisible ? "Hide preview details" : "Show preview details")
                        viewModes
                    }.padding(12)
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
                Divider()
                scrubber.padding(.horizontal,16).padding(.vertical,10)
            }
        }
        .background(AppTheme.background)
        .onChange(of: preview.layerIndex) { _, layer in
            if marker?.layer != layer { marker = nil }
            if let focusedIssueID, focusedIssueID != "layer-\(layer)",
               reviewIssues.first(where: { $0.id == focusedIssueID })?.layer != layer {
                self.focusedIssueID = nil
            }
        }
        .onChange(of: preview.renderedIndex) { _, index in
            guard let index, marker == nil, let focusedIssueID,
                  let location = preview.currentIslandLocation else { return }
            let targetLayer = reviewIssues.first(where: { $0.id == focusedIssueID })?.layer
            if targetLayer == index || focusedIssueID == "layer-\(index)" {
                marker = IssueMarker(layer: index, location: location, isError: true)
            }
        }
        .onChange(of: preview.isOpening) { _, opening in
            if opening { marker = nil; focusedIssueID = nil }
        }
        .alert("Print preview", isPresented: Binding(get: { preview.errorMessage != nil }, set: { if !$0 { preview.errorMessage = nil } })) {
            Button("OK") { preview.errorMessage = nil }
        } message: { Text(preview.errorMessage ?? "") }
    }

    private var viewModes: some View {
        HStack(spacing: 4) {
            ForEach(Mode.allCases, id: \.self) { option in
                Button { mode = option } label: {
                    Image(systemName: option.icon).font(.system(size: 14, weight: .medium))
                        .frame(width: 32, height: 30)
                        .foregroundStyle(mode == option ? Color.white : Color.primary)
                        .contentShape(RoundedRectangle(cornerRadius: 8))
                }.buttonStyle(SurfaceButtonStyle(cornerRadius: 8, selected: mode == option)).help(option.rawValue)
                    .accessibilityLabel(option.rawValue)
                    .accessibilityAddTraits(mode == option ? .isSelected : [])
            }
        }.padding(4).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var modelView: some View {
        MetalViewport(workspace: workspace, clipHeight: preview.cutHeight,
                      sectionImage: preview.image, previewSupports: preview.sliceSupportMesh,
                      previewLift: Float(preview.plate?.lift ?? 0))
            .frame(minWidth: 180,minHeight: 200)

    }
    private var sliceView: some View {
        ZStack {
            Color.black
            if let image = preview.image {
                Image(decorative:image,scale:1).resizable().interpolation(.none)
                    .aspectRatio(preview.aspect,contentMode:.fit)
                    .scaleEffect(x:1,y:-1).padding(12)
                if preview.renderedIndex == preview.layerIndex {
                    GeometryReader { geometry in
                        let aspect = preview.aspect.width/preview.aspect.height
                        let w = min(max(1,geometry.size.width-24),max(1,geometry.size.height-24)*aspect)
                        let h = w/aspect
                        if preview.currentIssues.contains(where: { $0.contains("screen edge") }) {
                            Rectangle().stroke(AppTheme.warning,lineWidth:1.5).frame(width:w,height:h)
                                .position(x:geometry.size.width/2,y:geometry.size.height/2)
                        }
                    }.allowsHitTesting(false)
                }
                if let marker, marker.layer == preview.renderedIndex {
                    GeometryReader { geometry in
                        let aspect = preview.aspect.width / preview.aspect.height
                        let width = min(max(1, geometry.size.width - 24), max(1, geometry.size.height - 24) * aspect)
                        let height = width / aspect
                        let point = CGPoint(x: (geometry.size.width - width) / 2 + marker.location.x * width,
                                            y: (geometry.size.height - height) / 2 + (1 - marker.location.y) * height)
                        Path { path in
                            for sign in [-1.0, 1.0] {
                                path.move(to: CGPoint(x: point.x + 4 * sign, y: point.y))
                                path.addLine(to: CGPoint(x: point.x + 13 * sign, y: point.y))
                                path.move(to: CGPoint(x: point.x, y: point.y + 4 * sign))
                                path.addLine(to: CGPoint(x: point.x, y: point.y + 13 * sign))
                            }
                        }
                        .stroke(Color.black, lineWidth: 4)
                        .overlay {
                            Path { path in
                                path.move(to: CGPoint(x: point.x - 12, y: point.y))
                                path.addLine(to: CGPoint(x: point.x + 12, y: point.y))
                                path.move(to: CGPoint(x: point.x, y: point.y - 12))
                                path.addLine(to: CGPoint(x: point.x, y: point.y + 12))
                            }.stroke(marker.isError ? Color.red : AppTheme.warning, lineWidth: 2)
                        }
                    }.allowsHitTesting(false).accessibilityHidden(true)
                    .task(id: marker.id) {
                        try? await Task.sleep(for: .seconds(2.5))
                        if !Task.isCancelled, self.marker?.id == marker.id { self.marker = nil }
                    }
                }
            } else if preview.isOpening || preview.layerCount>0 { ProgressView("Slicing plate…") }
            else {
                Text(preview.plateError ?? preview.currentIssues.first ?? "Add models in Prepare to preview layers.")
                    .foregroundStyle(preview.plateError != nil || preview.currentIssues.contains(where: { $0.contains("cannot") }) ? Color.red:Color.secondary).padding()
            }
        }.frame(minWidth:180,minHeight:200)
        .environment(\.colorScheme, .dark)
    }
    private func jumpToIssue(_ issue:PrintPreview.Issue) {
        if mode == .model { mode = preview.plate == nil ? .slice:.split }
        preview.showIssue(issue)
    }

    private var scrubber: some View {
        HStack(spacing: 12) {
            Button { preview.step(-1) } label: { Image(systemName: "chevron.left") }.configuredShortcut(.previousLayer)
            Button { preview.step(1) } label: { Image(systemName: "chevron.right") }.configuredShortcut(.nextLayer)
            if preview.layerCount > 0 {
                VStack(spacing: 0) {
                    Slider(value: Binding(get: { Double(preview.layerIndex) }, set: { preview.layerIndex = Int($0.rounded()) }),
                           in: 0...Double(max(preview.layerCount - 1, 1))).disabled(preview.layerCount < 2)
                        .accessibilityLabel("Layer")
                    Canvas { context, size in
                        for (layer, error) in sliderMarks {
                            let x = 8 + Double(layer) / Double(max(preview.layerCount - 1, 1)) * max(size.width - 16, 1)
                            context.fill(Path(CGRect(x: x - 1, y: 0, width: 2, height: 5)),
                                         with: .color(error ? .red : AppTheme.warning))
                        }
                    }.frame(height: 5).allowsHitTesting(false).accessibilityHidden(true)
                }
                HStack(spacing: 3) {
                    Button { navigateIssue(-1) } label: { Image(systemName: "backward.end") }
                        .help("Previous issue").accessibilityLabel("Previous issue")
                    Button { navigateIssue(1) } label: { Image(systemName: "forward.end") }
                        .help("Next issue").accessibilityLabel("Next issue")
                }.disabled(reviewIssues.isEmpty)
                Text("Layer")
                TextField("Layer", value: Binding(get: { preview.layerIndex+1 }, set: { preview.layerIndex = min(max($0-1,0),preview.layerCount-1) }), format: .number)
                    .textFieldStyle(.roundedBorder).frame(width: 65)
                Text("/ \(preview.layerCount)").monospacedDigit()
            } else { Spacer() }
        }.disabled(preview.layerCount == 0)
    }

    private var details: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if preview.file != nil {
                    Text(preview.name).font(.system(size: 14,weight: .semibold)).lineLimit(2)
                }
                if let thumbnail = preview.thumbnail {
                    Image(nsImage: thumbnail).resizable().aspectRatio(contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 8))
                }
                section("Print estimate") {
                    if let seconds = preview.estimatedSeconds { row("Time",Duration.seconds(seconds).formatted(.units(allowed: [.hours,.minutes],width: .abbreviated))) }
                    if let volume = preview.estimatedVolume { row("Resin", "\(volume.formatted(.number.precision(.fractionLength(2)))) ml") }
                    else { row("Resin",preview.isChecking ? "Calculating…" : "Unavailable") }
                    HStack {
                        Text("Price / litre")
                        TextField("Price",value: $pricePerLitre,format: .number).textFieldStyle(.roundedBorder).frame(width: 72)
                    }.font(.system(size: 11))
                    if let volume = preview.estimatedVolume, let cost = PrintEstimate.cost(millilitres: volume,pricePerLitre: pricePerLitre) {
                        row("Material cost",cost.formatted(.currency(code: "USD")))
                    } else { row("Material cost","Enter resin price") }
                    if let plate = preview.plate {
                        Divider().overlay(AppTheme.propertySeparator)
                        row("Total layers",plate.count.formatted())
                        row("Layer height","\(plate.thickness.formatted()) mm")
                        row("Current Z","\((Double(preview.layerIndex+1)*plate.thickness).formatted()) mm")
                    }
                    DisclosureGroup("Estimate details") {
                        Text("Approximate volume and preset motion timing. Warmup and handling are excluded. Price is USD/litre.")
                            .font(.system(size: 11)).foregroundStyle(.secondary).padding(.top, 6)
                    }.font(.system(size: 11))
                }
                issueSection
                if let file = preview.file {
                    section("Job") {
                        if let resin = file.activeResin { row("Resin", resin.split(separator: "@").dropFirst().joined(separator: " · ")) }
                        row("Layers", file.layers.count.formatted())
                        if let last = file.layers.last { row("Height", "\((last.height + last.thickness).formatted(.number.precision(.fractionLength(2)))) mm") }
                        if let summary = file.summary {
                            row("Print time", Duration.seconds(summary.printTime).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))
                            row("Volume", "\(summary.volume.formatted(.number.precision(.fractionLength(1)))) ml")
                        }
                        if let version = file.softwareVersion { row("Exported by", "Workshop \(version.prefix(5))") }
                    }
                    let layer = file.layers[preview.layerIndex]
                    section("Layer \(preview.layerIndex + 1)") {
                        row("Z", "\(layer.height.formatted(.number.precision(.fractionLength(3)))) mm")
                        row("Thickness", "\(layer.thickness.formatted(.number.precision(.fractionLength(3)))) mm")
                        row("Exposure", "\(layer.exposure.formatted()) s")
                        row("Lift", "\(layer.liftHeight.formatted()) mm @ \(layer.liftSpeed.formatted())")
                        if let lit = preview.litPixels, preview.renderedIndex == preview.layerIndex {
                            let area = Double(lit) * file.machine.pixelX * file.machine.pixelY / 1_000_000
                            row("Exposed area", "\(area.formatted(.number.precision(.fractionLength(1)))) mm²")
                        }
                    }
                    section("Screen") {
                        row("Resolution", "\(file.machine.resolutionX) × \(file.machine.resolutionY)")
                        row("Pixel", "\(file.machine.pixelX.formatted(.number.precision(.fractionLength(1)))) × \(file.machine.pixelY.formatted(.number.precision(.fractionLength(1)))) µm")
                    }
                    Text("Raw LCD image as stored in the file, before the printer's \(Int(file.machine.rotateZ))° rotation. The Y pixel size is as declared and not yet physically verified.")
                        .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }.font(.system(size: 12)).tint(.primary).padding(12)
        }
    }

    private var reviewIssues: [ReviewIssue] {
        var result: [ReviewIssue] = []
        if preview.file == nil {
            if !workspace.visibleObjects.isEmpty, let error = preview.plateError {
                result.append(ReviewIssue(id: "plate-setup", group: "Plate", title: "Cannot slice this plate",
                                          detail: error + " Review in Prepare.", isError: true, needsPrepare: true))
            }
            for object in workspace.visibleObjects {
                var physical = object; physical.transform.position.z += Float(SupportScene.lift(for: object, defaults: workspace.supportDefaults))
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
        if let plate = preview.plate, let diagnostics = plate.supports?.diagnostics {
            let points = diagnostics.unresolvedPoints + diagnostics.unresolvedSurfacePoints
            for (index, point) in points.prefix(100).enumerated() {
                let layer = min(max(Int(floor((point.z + plate.lift) / plate.thickness)), 0), plate.count - 1)
                result.append(ReviewIssue(id: "support-\(index)", group: "Support coverage",
                    title: index < diagnostics.unresolvedPoints.count ? "Unattached start" : "Unreached surface",
                    detail: "Layer \(layer+1) · X \(point.x.formatted(.number.precision(.fractionLength(1))))  Y \(point.y.formatted(.number.precision(.fractionLength(1)))) mm",
                    isError: index < diagnostics.unresolvedPoints.count, layer: layer,
                    location: SIMD2((point.x + 111.5) / 223, (point.y + 63) / 126)))
            }
        }
        var layers = preview.issues
        if preview.renderedIndex == preview.layerIndex {
            for message in preview.currentIssues {
                let title = message.replacingOccurrences(of: ", highlighted red", with: "")
                let issue = PrintPreview.Issue(layer: preview.layerIndex, message: title,
                                              location: title.contains("unsupported island") ? preview.currentIslandLocation : nil)
                if !layers.contains(where: { $0.id == issue.id }) { layers.append(issue) }
            }
        }
        for issue in layers {
            result.append(ReviewIssue(id: issue.id, group: "Layers", title: issue.message,
                                      detail: "Go to layer \(issue.layer+1)", isError: issue.isError,
                                      layer: issue.layer, location: issue.location))
        }
        return result
    }

    private var sliderMarks: [Int: Bool] {
        var marks = preview.warningLayers
        for issue in reviewIssues {
            if let layer = issue.layer { marks[layer] = (marks[layer] ?? false) || issue.isError }
        }
        return marks
    }

    private var issueSection: some View {
        section("Issues") {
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
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            if items.isEmpty && !checking {
                if preview.checkedLayers > 0 {
                    Label("No issues detected", systemImage: "checkmark.circle").foregroundStyle(.green)
                } else {
                    Text("Checks appear after slicing.").font(.system(size: 11)).foregroundStyle(.secondary)
                }
            } else if !items.isEmpty {
                Text("\(items.count) issues shown").font(.system(size: 12, weight: .semibold))
                ForEach(["Plate", "Models", "Support coverage", "Layers"], id: \.self) { group in
                    let grouped = items.filter { $0.group == group }
                    if !grouped.isEmpty {
                        Text(group).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                        ForEach(grouped) { issue in
                            PreviewIssueRow(title: issue.title, detail: issue.detail, isError: issue.isError,
                                            selected: focusedIssueID == issue.id) { activate(issue) }
                        }
                    }
                }
            }
            if preview.issueCount > preview.issues.count {
                Text("Showing the first 200 layer issues. The slider marks all affected layers.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            if let diagnostics = preview.plate?.supports?.diagnostics,
               diagnostics.unresolvedStarts + diagnostics.unresolvedSurfaceRegions > 100 {
                Text("Showing the first 100 support locations.").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            DisclosureGroup("Passed checks", isExpanded: $passedChecksExpanded) {
                VStack(alignment: .leading, spacing: 8) {
                    if preview.file == nil {
                        ForEach(workspace.visibleObjects.filter {
                            var physical = $0
                            physical.transform.position.z += Float(SupportScene.lift(for: $0, defaults: workspace.supportDefaults))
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
                }.font(.system(size: 11)).foregroundStyle(.green).padding(.top, 6)
            }.font(.system(size: 11))
            DisclosureGroup("What is checked?") {
                Text("Mesh edges, sampled support reach and layer islands are checked. Thin features, resin traps and printing forces still need review.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).padding(.top, 6)
            }.font(.system(size: 11))
        }
    }

    private func activate(_ issue: ReviewIssue) {
        NSApp.keyWindow?.makeFirstResponder(nil)
        focusedIssueID = issue.id
        if issue.needsPrepare {
            sidebarVisible = true
            workspace.tab = .prepare
            marker = nil
            return
        }
        if let model = issue.model, let object = workspace.objects.first(where: { $0.id == model }) {
            workspace.select(model)
            if preview.plate == nil { workspace.tab = .prepare }
            else { mode = .model }
            workspace.cameraCommand = .init(action: .frame(workspace.displayObjects.first(where: { $0.id == model })?.worldBounds ?? object.worldBounds))
            marker = nil
            return
        }
        guard let layer = issue.layer else { return }
        jumpToIssue(.init(layer: layer, message: issue.title, location: issue.location))
        if let location = issue.location, (0...1).contains(location.x), (0...1).contains(location.y) {
            marker = IssueMarker(layer: layer, location: location, isError: issue.isError)
        } else { marker = nil }
    }

    private func navigateIssue(_ direction: Int) {
        var all = reviewIssues
        let represented = Set(all.compactMap(\.layer))
        for (layer, error) in preview.warningLayers where !represented.contains(layer) {
            all.append(ReviewIssue(id: "layer-\(layer)", group: "Layers",
                                   title: error ? "Layer needs review" : "Layer warning",
                                   detail: "Go to layer \(layer+1)", isError: error, layer: layer))
        }
        let items = all.sorted { ($0.layer ?? -1, $0.id) < ($1.layer ?? -1, $1.id) }
        guard !items.isEmpty else { return }
        if let index = items.firstIndex(where: { $0.id == focusedIssueID }) {
            activate(items[(index + direction + items.count) % items.count])
        } else if direction > 0 {
            activate(items.first(where: { ($0.layer ?? -1) > preview.layerIndex }) ?? items[0])
        } else {
            activate(items.last(where: { ($0.layer ?? -1) < preview.layerIndex }) ?? items[items.count-1])
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        PreviewDetailsSection(title,content: content)
    }
    private func row(_ label: String, _ value: String) -> some View {
        LabeledContent(label, value: value).font(.system(size: 12)).monospacedDigit()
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
                    Text(title).font(.system(size: 12, weight: .medium))
                        .foregroundStyle(isError ? Color.red : AppTheme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(SurfaceButtonStyle(background: AppTheme.panelInputBackground, cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8).strokeBorder(
                selected ? (isError ? Color.red : AppTheme.warning) : Color.clear, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .accessibilityLabel(title + ", " + detail)
        .accessibilityHint("Review this issue")
    }
}

/// Consistent neutral hierarchy for Preview's docked diagnostics panel.
struct PreviewDetailsSection<Content: View>: View {
    let title: String
    let content: Content
    init(_ title: String,@ViewBuilder content: () -> Content) {
        self.title = title; self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading,spacing: 0) {
            Text(title).font(.system(size: 13,weight: .semibold))
                .frame(maxWidth: .infinity,alignment: .leading)
                .padding(.horizontal,12).padding(.top,14).padding(.bottom,6)
            VStack(alignment: .leading,spacing: 9) { content }
                .font(.system(size: 12)).frame(maxWidth: .infinity,alignment: .leading)
                .padding(12)
        }.background(AppTheme.panelBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12,style: .continuous))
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
