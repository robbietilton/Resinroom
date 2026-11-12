import SwiftUI
import UniformTypeIdentifiers
import ResinroomCore

/// Make or edit a resin: type its settings, or copy them from a print file exported for the same printer.
struct CustomResinSheet: View {
    @ObservedObject var workspace: Workspace
    let editing: MaterialProfile?
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var baseID = ""
    @State private var layerHeight = 0.05
    @State private var exposure = 2.0
    @State private var bottomExposure = 30.0
    @State private var bottomLayers = 5.0
    @State private var transitionLayers = 0.0
    @State private var problem: String?
    @State private var confirmDelete = false

    /// Elegoo .goo printers step through transition layers and have no Workshop preset to start from.
    private var isGoo: Bool { (try? workspace.printerProfile)?.definition.file.format == .elegooGoo }
    /// P1 resins start from a factory preset, which supplies the lift and other motion settings.
    private var bases: [MaterialProfile] { workspace.materials.filter { !$0.isCustom } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(editing == nil ? "New custom resin" : "Edit resin").font(.title2.bold())
            Text("For the \(workspace.printerKey). Settings are on the bottle or the resin maker’s site, or copy them from a print file.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            TextField("Name", text: $name).textFieldStyle(.roundedBorder)
            if !isGoo {
                Picker("Starts from", selection: $baseID) {
                    ForEach(bases) { Text($0.label).tag($0.id) }
                }
                .help("Its lift and other motion settings are used; the values below replace its layer height and exposures.")
            }
            VStack(alignment: .leading, spacing: 8) {
                field("Layer height", DragNumberField(value: $layerHeight, label: "Layer height", unit: "mm", range: 0.01...0.2, step: 0.01, width: 140))
                field("Normal exposure", DragNumberField(value: $exposure, label: "Normal exposure", unit: "s", range: 0.1...60, step: 0.1, width: 140))
                field("Bottom exposure", DragNumberField(value: $bottomExposure, label: "Bottom exposure", unit: "s", range: 1...200, step: 1, width: 140))
                field("Bottom layers", DragNumberField(value: $bottomLayers, label: "Bottom layers", unit: "", range: 1...50, step: 1, width: 140))
                if isGoo {
                    field("Transition layers", DragNumberField(value: $transitionLayers, label: "Transition layers", unit: "", range: 0...30, step: 1, width: 140))
                        .help("Layers after the bottom ones that step evenly down to the normal exposure.")
                }
            }
            HStack {
                Button("Copy from Print File…", action: copyFromFile)
                if let problem { Text(problem).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
            }
            HStack {
                DialogActionButton(title: "Cancel", kind: .plain) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if let editing {
                    DialogActionButton(title: "Delete Resin", kind: .destructive) { confirmDelete = true }
                        .confirmationDialog("Delete \(editing.resin)?", isPresented: $confirmDelete) {
                            Button("Delete", role: .destructive) { workspace.deleteCustomResin(editing.id); dismiss() }
                        } message: { Text("Plates using it go back to no resin.") }
                }
                DialogActionButton(title: "Save", kind: .primary, action: save).keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || (!isGoo && baseID.isEmpty))
            }
        }
        .padding(28).frame(width: 460)
        .onAppear {
            let start = editing ?? workspace.material
            if let editing { name = editing.resin }
            if let start {
                layerHeight = start.layerHeight; exposure = start.exposure; bottomExposure = start.bottomExposure
                bottomLayers = Double(start.bottomLayers); transitionLayers = Double(start.transitionLayers)
            } else if isGoo, case .goo(_, let s)? = (try? workspace.printerProfile)?.format {
                transitionLayers = Double(s.transitionLayers)
            }
            let defaultBase = editing?.baseID ?? workspace.material.map { $0.baseID ?? $0.id } ?? (try? workspace.printerProfile)?.activeResin
            baseID = bases.first { $0.id == defaultBase }?.id ?? bases.first?.id ?? ""
        }
    }

    private func field(_ title: String, _ input: some View) -> some View {
        HStack(spacing: 12) {
            Text(title).frame(width: 130, alignment: .leading)
            input
            Spacer(minLength: 0)
        }
    }

    private func copyFromFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Set(PrinterDefinition.all.map(\.file.extension)).sorted().compactMap { UTType(filenameExtension: $0) }
        panel.message = "Choose a print file exported for the \(workspace.printerKey) with the resin you want."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let read = try PrintFileSettings.read(url)
            guard read.printer == workspace.printerKey else {
                problem = "That file is for \(read.printer ?? "another printer"), not the \(workspace.printerKey)."; return
            }
            layerHeight = read.layerHeight; exposure = read.exposure; bottomExposure = read.bottomExposure
            bottomLayers = Double(read.bottomLayers); transitionLayers = Double(read.transitionLayers)
            if name.trimmingCharacters(in: .whitespaces).isEmpty, let resin = read.resinName, resin != "Profile" { name = resin }
            problem = nil
        } catch { problem = error.localizedDescription }
    }

    private func save() {
        let base = isGoo ? nil : bases.first { $0.id == baseID }
        let resin = MaterialProfile.custom(id: editing?.id ?? "custom:" + UUID().uuidString,
                                           name: name.trimmingCharacters(in: .whitespaces), printer: workspace.printerKey,
                                           layerHeight: layerHeight, exposure: exposure, bottomExposure: bottomExposure,
                                           bottomLayers: Int(bottomLayers.rounded()),
                                           transitionLayers: isGoo ? Int(transitionLayers.rounded()) : 0, base: base)
        do { _ = try PP1Writer.LayerSettings(preset: resin) } catch { problem = error.localizedDescription; return }
        workspace.saveCustomResin(resin); dismiss()
    }
}
