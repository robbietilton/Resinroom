import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ResinroomCore

/// Opens a .pp1 read-only and renders one decoded layer at a time. Decoding is serialized so scrubbing
/// never holds more than one full-resolution layer (~68 MB on the P1) in memory.
@MainActor
final class PrintPreview: ObservableObject {
    @Published private(set) var file: PP1File?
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
        var id: String { "\(layer):\(message)" }
    }
    @Published private(set) var issues: [Issue] = []
    @Published private(set) var issueCount = 0
    @Published private(set) var checkedLayers = 0
    @Published private(set) var isChecking = false
    private var checkTask: Task<Void, Never>?
    private var rendering = false
    private var generation = UUID()

    func choose() -> Bool {
        let panel = NSOpenPanel(); panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: "pp1") ?? .data]
        panel.message = "Open a Photon P1 print file to inspect its layers. The file is not modified."
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        open(url); return true
    }

    func open(_ url: URL) {
        checkTask?.cancel(); issues = []; issueCount = 0; checkedLayers = 0; isChecking = false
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
                self.file = file; thumbnail = preview.flatMap(NSImage.init(data:)); isOpening = false
                checkLayers(file, revision: revision)
                if layerIndex == 0 { requestRender() } else { layerIndex = 0 }
            } catch {
                guard generation == revision else { return }
                isOpening = false; errorMessage = error.localizedDescription
            }
        }
    }

    func step(_ delta: Int) {
        guard let file else { return }
        layerIndex = min(max(layerIndex + delta, 0), file.layers.count - 1)
    }

    private func checkLayers(_ file: PP1File, revision: UUID) {
        isChecking = true
        checkTask = Task {
            let worker = Task.detached(priority: .utility) { [weak self] () throws -> ([Issue], Int) in
                var issues: [Issue] = []; var total = 0
                for i in file.layers.indices {
                    try Task.checkCancellation()
                    let messages: [String]
                    do { messages = try file.layer(i).basicIssues }
                    catch { messages = ["Layer cannot be decoded: " + error.localizedDescription] }
                    for message in messages {
                        total += 1
                        if issues.count < 200 { issues.append(Issue(layer: i, message: message)) }
                    }
                    if i % 32 == 0 || i == file.layers.count-1 {
                        Task { @MainActor [weak self] in
                            guard let self, self.generation == revision else { return }
                            self.checkedLayers = i+1
                        }
                    }
                }
                return (issues, total)
            }
            do {
                let result = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                guard generation == revision else { return }
                issues = result.0; issueCount = result.1; checkedLayers = file.layers.count; isChecking = false
            } catch {
                guard generation == revision else { return }
                isChecking = false
            }
        }
    }

    private func requestRender() {
        guard !rendering, let file, file.layers.indices.contains(layerIndex) else { return }
        rendering = true
        let index = layerIndex, revision = generation
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<(CGImage?, Int), Error> in
                Result {
                    let raster = try file.layer(index)
                    return (Self.image(raster.downsampled(factor: 8)), raster.litPixels)
                }
            }.value
            rendering = false
            guard generation == revision else { requestRender(); return }
            switch result {
            case .success(let (image, lit)): self.image = image; litPixels = lit; renderedIndex = index
            case .failure(let error): errorMessage = error.localizedDescription
            }
            if layerIndex != index { requestRender() } // Catch up with the latest scrub position.
        }
    }

    nonisolated private static func image(_ raster: LayerRaster) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(raster.pixels) as CFData) else { return nil }
        return CGImage(width: raster.width, height: raster.height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: raster.width,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0), provider: provider,
                       decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}

struct PrintPreviewView: View {
    @ObservedObject var preview: PrintPreview
    private let accent = Color(red: 0.47, green: 0.87, blue: 0.71)

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                ZStack {
                    Color.black
                    if let file = preview.file, let image = preview.image {
                        // Physical aspect from the declared print area; the P1's LCD pixels are not square.
                        Image(decorative: image, scale: 1).resizable().interpolation(.none)
                            .aspectRatio(CGSize(width: file.machine.printSize.x, height: file.machine.printSize.y), contentMode: .fit)
                            .border(Color.white.opacity(0.15)).padding(16)
                    } else if preview.isOpening || preview.file != nil {
                        ProgressView(preview.isOpening ? "Reading print file…" : "Decoding layer…")
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "square.3.layers.3d").font(.system(size: 34, weight: .light)).foregroundStyle(accent)
                            Text("Inspect a print file").font(.title3)
                            Button("Open .pp1…") { _ = preview.choose() }
                        }
                    }
                }
                Divider()
                scrubber.padding(.horizontal, 16).padding(.vertical, 10)
            }
            Divider()
            details.frame(width: 270)
        }
        .background(Color(red: 0.075, green: 0.085, blue: 0.10))
        .alert("Print preview", isPresented: Binding(get: { preview.errorMessage != nil }, set: { if !$0 { preview.errorMessage = nil } })) {
            Button("OK") { preview.errorMessage = nil }
        } message: { Text(preview.errorMessage ?? "") }
    }

    private var scrubber: some View {
        HStack(spacing: 12) {
            Button { preview.step(-1) } label: { Image(systemName: "chevron.left") }.keyboardShortcut(.leftArrow, modifiers: [])
            Button { preview.step(1) } label: { Image(systemName: "chevron.right") }.keyboardShortcut(.rightArrow, modifiers: [])
            if let file = preview.file, file.layers.count > 1 {
                Slider(value: Binding(get: { Double(preview.layerIndex) }, set: { preview.layerIndex = Int($0.rounded()) }),
                       in: 0...Double(file.layers.count - 1))
                Text("Layer \(preview.layerIndex + 1) of \(file.layers.count)").monospacedDigit().frame(width: 140, alignment: .trailing)
            } else { Spacer() }
        }.disabled(preview.file == nil)
    }

    private var details: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(preview.name.isEmpty ? "No file" : preview.name).font(.headline).lineLimit(2)
                if let thumbnail = preview.thumbnail {
                    Image(nsImage: thumbnail).resizable().aspectRatio(contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 8))
                }
                if let file = preview.file {
                    section("Slice checks") {
                        if preview.isChecking {
                            ProgressView(value: Double(preview.checkedLayers), total: Double(max(file.layers.count, 1)))
                            Text("Checking \(preview.checkedLayers) / \(file.layers.count) layers…").font(.caption)
                        } else {
                            Text(preview.issueCount == 0 ? "No empty, edge-touching, or undecodable layers found." : "\(preview.issueCount) layer warnings")
                                .font(.caption).foregroundStyle(preview.issueCount == 0 ? Color.secondary : .orange)
                        }
                        ForEach(preview.issues) { issue in
                            Button("Layer \(issue.layer+1): \(issue.message)") { preview.layerIndex = issue.layer }
                                .font(.caption).buttonStyle(.link)
                        }
                        if preview.issueCount > preview.issues.count { Text("Showing the first 200 warnings.").font(.caption) }
                        Text("Island, cavity, and mechanical support checks are not available yet.").font(.caption).foregroundStyle(.secondary)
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
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }.padding(18)
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased()).font(.system(size: 10, weight: .bold)).tracking(1.2).foregroundStyle(accent)
            content()
        }
    }
    private func row(_ label: String, _ value: String) -> some View {
        LabeledContent(label, value: value).font(.caption)
    }
}

struct PrintPreviewCommands: Commands {
    let preview: PrintPreview
    let workspace: Workspace
    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Open Print File…") { if preview.choose() { workspace.tab = .prepare; workspace.showSlicePreview = true } }
                .keyboardShortcut("o", modifiers: [.command, .shift])
        }
    }
}
