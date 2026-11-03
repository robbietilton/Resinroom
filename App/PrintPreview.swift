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
    @Published private(set) var binaryImage: CGImage?
    @Published private(set) var islandRegions:[IslandAnalysis.Region] = []
    @Published var showIssues = true
    private(set) var rasterSize = CGSize(width:1,height:1)
    @Published private(set) var renderedIndex: Int?
    @Published private(set) var litPixels: Int?
    @Published private(set) var isOpening = false
    @Published var errorMessage: String?
    struct Issue: Identifiable, Sendable {
        let layer: Int
        let message: String
        var id: String { "\(layer):\(message)" }
        var isError:Bool { message.localizedCaseInsensitiveContains("cannot") || message.localizedCaseInsensitiveContains("unsupported island") }
    }
    @Published private(set) var issues: [Issue] = []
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
        plate = nil; file = nil; image = nil; binaryImage = nil; islandRegions = []; sourceURL = nil; thumbnail = nil; plateError = nil
        estimatedVolume = nil; estimatedSeconds = nil; sliceSupportMesh = nil
        renderedIndex = nil; currentIssues = []; issues = []; issueCount = 0; checkedLayers = 0; isChecking = false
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
        checkTask?.cancel(); issues = []; issueCount = 0; checkedLayers = 0; isChecking = false
        let revision = UUID(); generation = revision
        isOpening = true; file = nil; image = nil; binaryImage = nil; islandRegions = []; renderedIndex = nil; litPixels = nil; thumbnail = nil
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
        showIssues = true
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
            let worker = Task.detached(priority: .utility) { [weak self] () throws -> ([Issue], Int, Double) in
                let count = plate?.count ?? file?.layers.count ?? 0
                var issues: [Issue] = [], total = 0, volume = 0.0
                var previous: LayerRaster?
                for i in 0..<count {
                    try Task.checkCancellation()
                    var messages: [String] = []
                    do {
                        let raster: LayerRaster
                        if let plate { raster = try plate.layer(i) }
                        else if let file { raster = try file.layer(i).downsampled(factor: 8) }
                        else { throw CancellationError() }
                        messages = raster.basicIssues
                        let islands = try IslandAnalysis.inspect(raster, previous: previous)
                        if islands.count > 0 { messages.append("\(islands.count) unsupported island region(s)") }
                        previous = raster
                        if let plate {
                            volume += PrintEstimate.millilitres(raster,pitchX: plate.raster.pitchX,pitchY: plate.raster.pitchY,thickness: plate.thickness)
                        }
                    } catch is CancellationError { throw CancellationError() }
                    catch { previous = nil; messages = ["Layer cannot be analyzed: " + error.localizedDescription] }
                    for message in messages {
                        total += 1
                        if issues.count < 200 { issues.append(Issue(layer: i, message: message)) }
                    }
                    if i % 8 == 0 || i == count-1 {
                        Task { @MainActor [weak self] in
                            guard let self, self.generation == revision else { return }
                            self.checkedLayers = i+1
                        }
                    }
                }
                return (issues, total, volume)
            }
            do {
                let result = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                guard generation == revision else { return }
                issues = result.0; issueCount = result.1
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
            let result = await Task.detached(priority: .userInitiated) { () -> Result<(CGImage?, CGImage?, Int, [String], [IslandAnalysis.Region], CGSize), Error> in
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
                    return (Self.image(raster, islands:islands.mask),Self.image(raster,islands:[]),raster.litPixels,warnings,
                            islands.regions,CGSize(width:raster.width,height:raster.height))
                }
            }.value
            rendering = false
            guard generation == revision else { requestRender(); return }
            switch result {
            case .success(let (image,binary,lit,warnings,regions,size)):
                guard layerIndex == index else { requestRender(); return }
                binaryImage = binary; islandRegions = regions; rasterSize = size
                self.image = image; litPixels = lit; renderedIndex = index; currentIssues = warnings
            case .failure(let error):
                image = nil; binaryImage = nil; islandRegions = []; renderedIndex = index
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
    @AppStorage("resinPricePerLitre") private var pricePerLitre: Double = 0
    private let accent = AppTheme.accent

    var body: some View {
        HStack(spacing: 0) {
            details.frame(width: 280)
            Divider().frame(width: 1)
            VStack(spacing: 0) {
                Group {
                if mode == .split && preview.plate != nil {
                    HSplitView { modelView; sliceView }
                } else if mode == .model && preview.plate != nil { modelView }
                else { sliceView }
                }
                .overlay(alignment: .topLeading) { viewModes.padding(12) }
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
                        .background(mode == option ? accent : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(RoundedRectangle(cornerRadius: 8))
                }.buttonStyle(.plain).help(option.rawValue)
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
            .overlay(alignment:.topLeading) {
                if !workspace.xrayEnabled { StudioShadingControls(workspace:workspace).padding(.leading,12).padding(.top,64) }
            }
    }
    private var sliceView: some View {
        ZStack {
            Color.black
            if let image = preview.showIssues ? preview.image : preview.binaryImage {
                Image(decorative:image,scale:1).resizable().interpolation(.none)
                    .aspectRatio(preview.aspect,contentMode:.fit)
                    .scaleEffect(x:1,y:-1).padding(12)
                if preview.showIssues,preview.renderedIndex == preview.layerIndex {
                    GeometryReader { geometry in
                        let aspect = preview.aspect.width/preview.aspect.height
                        let w = min(max(1,geometry.size.width-24),max(1,geometry.size.height-24)*aspect)
                        let h = w/aspect
                        if preview.currentIssues.contains(where: { $0.contains("screen edge") }) {
                            Rectangle().stroke(Color.yellow,lineWidth:1.5).frame(width:w,height:h)
                                .position(x:geometry.size.width/2,y:geometry.size.height/2)
                        }
                    }.allowsHitTesting(false)
                }
            } else if preview.isOpening || preview.layerCount>0 { ProgressView("Slicing plate…") }
            else {
                Text(preview.plateError ?? preview.currentIssues.first ?? "Add models in Prepare to preview layers.")
                    .foregroundStyle(preview.plateError != nil || preview.currentIssues.contains(where: { $0.contains("cannot") }) ? Color.red:Color.secondary).padding()
            }
        }.frame(minWidth:180,minHeight:200)
        .overlay(alignment:.topTrailing) {
            VStack(alignment:.trailing,spacing:6) {
                Button { preview.showIssues.toggle() } label: {
                    Label("Show issues",systemImage:preview.showIssues ? "eye":"eye.slash")
                        .padding(.horizontal,12).padding(.vertical,8)
                }.buttonStyle(SurfaceButtonStyle(selected:preview.showIssues))
                if preview.showIssues {
                    Text("Red: unsupported islands").font(.system(size:10)).foregroundStyle(.secondary)
                    if preview.renderedIndex == preview.layerIndex,preview.currentIssues.contains(where: { $0.contains("cannot") }) {
                        Label("Layer analysis failed",systemImage:"xmark.octagon").font(.system(size:11)).foregroundStyle(.red)
                    } else if preview.renderedIndex == preview.layerIndex {
                        Label(preview.islandRegions.isEmpty ? "No islands detected on this layer" : "\(preview.islandRegions.count) island region(s)",
                              systemImage:preview.islandRegions.isEmpty ? "checkmark.circle":"exclamationmark.triangle")
                            .font(.system(size:11))
                            .foregroundStyle(preview.islandRegions.isEmpty ? Color.green:Color.red)
                    }
                }
                Text(preview.renderedIndex == preview.layerIndex ? "Layer \(preview.layerIndex+1)" : "Loading layer \(preview.layerIndex+1)…")
                    .font(.system(size:11)).foregroundStyle(.secondary)
            }.padding(12)
        }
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
                Slider(value: Binding(get: { Double(preview.layerIndex) }, set: { preview.layerIndex = Int($0.rounded()) }),
                       in: 0...Double(max(preview.layerCount - 1, 1))).disabled(preview.layerCount < 2)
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
                    Text("Approximate: display-resolution volume, preset motion timing, excludes warmup and handling. Price is USD/litre.").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                if !workspace.visibleObjects.isEmpty {
                    PreviewModelChecks(workspace: workspace)
                }
                if let plate=preview.plate,let diagnostics=plate.supports?.diagnostics {
                    section("Support coverage") {
                        let good=diagnostics.unresolvedStarts==0 && diagnostics.unresolvedSurfaceRegions==0
                        Label(good ? "No sampled coverage gaps":"Support coverage needs review",systemImage:good ? "checkmark.circle":"exclamationmark.triangle")
                            .foregroundStyle(good ? Color.green:Color.yellow)
                        if diagnostics.unresolvedStarts>0 {row("Unattached starts",diagnostics.unresolvedStarts.formatted())}
                        if diagnostics.unresolvedSurfaceRegions>0 {row("Unreached surfaces",diagnostics.unresolvedSurfaceRegions.formatted())}
                        ForEach(Array((diagnostics.unresolvedPoints+diagnostics.unresolvedSurfacePoints).prefix(12).enumerated()),id:\.offset) { _,point in
                            let index=min(max(Int(floor((point.z+plate.lift)/plate.thickness)),0),plate.count-1)
                            Button("Layer \(index+1) · X \(point.x.formatted(.number.precision(.fractionLength(1))))  Y \(point.y.formatted(.number.precision(.fractionLength(1)))) mm") {
                                jumpToIssue(.init(layer:index,message:"Support coverage"))
                            }.buttonStyle(.plain).font(.system(size:11)).foregroundStyle(.yellow)
                        }
                        Text("Checks sampled surface reach and layer attachment. Resin-specific strength and peel forces still need print calibration.")
                            .font(.system(size:11)).foregroundStyle(.secondary)
                    }
                }
                if preview.plate != nil {
                    section("Current layer checks") {
                        if preview.renderedIndex == preview.layerIndex {
                            if preview.currentIssues.isEmpty { Label("No layer warnings",systemImage: "checkmark.circle").foregroundStyle(.green) }
                            ForEach(preview.currentIssues, id: \.self) { Label($0,systemImage:"exclamationmark.triangle").font(.system(size:11)).foregroundStyle(($0.localizedCaseInsensitiveContains("cannot") || $0.localizedCaseInsensitiveContains("unsupported island")) ? Color.red:Color.yellow) }
                        } else { Text("Rendering layer…").font(.system(size: 11)) }
                        Text("Unsupported islands are highlighted red with Show issues enabled. Checks use adjacent-layer overlap at display resolution. Cavity and mechanical strength checks are not included.").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                if preview.plate != nil {
                    section("Whole plate checks") {
                        if preview.isChecking { ProgressView(value: Double(preview.checkedLayers),total: Double(max(preview.layerCount,1))); Text("\(preview.checkedLayers) / \(preview.layerCount) layers checked").font(.system(size: 11)) }
                        else {
                            Label(preview.issueCount == 0 ? "No layer warnings" : "\(preview.issueCount) layer issues",
                                  systemImage: preview.issueCount == 0 ? "checkmark.circle" : "exclamationmark.triangle")
                                .foregroundStyle(preview.issueCount == 0 ? Color.green : (preview.issues.contains(where: { $0.isError }) ? Color.red:Color.yellow))
                        }
                        ForEach(preview.issues) { issue in
                            Button("Go to layer \(issue.layer+1) · \(issue.message)") { jumpToIssue(issue) }.buttonStyle(.plain).font(.system(size:11)).foregroundStyle(issue.isError ? Color.red:Color.yellow)
                        }
                        Text("No detected islands is not a guarantee of print success; thin features and contacts need full-resolution validation.").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                if let file = preview.file {
                    section("Slice checks") {
                        if preview.isChecking {
                            ProgressView(value: Double(preview.checkedLayers), total: Double(max(file.layers.count, 1)))
                            Text("Checking \(preview.checkedLayers) / \(file.layers.count) layers…").font(.system(size: 11))
                        } else {
                            Text(preview.issueCount == 0 ? "No layer warnings" : "\(preview.issueCount) layer issues")
                                .font(.system(size: 11)).foregroundStyle(preview.issueCount == 0 ? Color.green : (preview.issues.contains(where: { $0.isError }) ? Color.red:Color.yellow))
                        }
                        ForEach(preview.issues) { issue in
                            Button("Go to layer \(issue.layer+1) · \(issue.message)") { jumpToIssue(issue) }
                                .font(.system(size:11)).buttonStyle(.plain).foregroundStyle(issue.isError ? Color.red:Color.yellow)
                        }
                        if preview.issueCount > preview.issues.count { Text("Showing the first 200 warnings.").font(.system(size: 11)) }
                        Text("Islands are checked at display resolution. Cavity and mechanical strength checks are not included.").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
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
            }.font(.system(size: 12)).tint(.white).padding(12)
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        PreviewDetailsSection(title,content: content)
    }
    private func row(_ label: String, _ value: String) -> some View {
        LabeledContent(label, value: value).font(.system(size: 12)).monospacedDigit()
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
