import SwiftUI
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

    /// The printer's default transition layers, when its files have them (Elegoo, newer Creality).
    private var defaultTransitions: Int? { (try? workspace.printerProfile)?.transitionLayers }
    /// Only Anycubic resins carry lift and other motion settings over from the resin they start from.
    private var keepsMotion: Bool { (try? workspace.printerProfile)?.definition.file.format == .anycubicPP1 }
    /// A new resin starts from one of the printer's own (Anycubic's or Elegoo's): picking one fills in its settings,
    /// and on the P1 its lift and other motion settings are kept.
    private var bases: [MaterialProfile] { workspace.materials.filter { !$0.isCustom } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(editing == nil ? "New custom resin" : "Edit resin").font(.title2.bold())
            Text("For the \(workspace.printerKey). Settings are on the bottle or the resin maker’s site.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            TextField("Name", text: $name).textFieldStyle(.roundedBorder)
            if !bases.isEmpty {
                Picker("Starts from", selection: Binding(get: { baseID }, set: { id in
                    baseID = id
                    // A similar resin's settings to start from; change any of them below.
                    if let base = bases.first(where: { $0.id == id }) {
                        layerHeight = base.layerHeight; exposure = base.exposure; bottomExposure = base.bottomExposure
                        bottomLayers = Double(base.bottomLayers); transitionLayers = Double(base.transitionLayers)
                    }
                })) {
                    ForEach(bases) { Text($0.label).tag($0.id) }
                }
                .help(!keepsMotion ? "Fills in a similar resin’s settings to start from." :
                        "Fills in a similar resin’s settings, and keeps its lift and other motion settings.")
            }
            VStack(alignment: .leading, spacing: 8) {
                field("Layer height", DragNumberField(value: $layerHeight, label: "Layer height", unit: "mm", range: 0.01...0.2, step: 0.01, width: 140))
                field("Normal exposure", DragNumberField(value: $exposure, label: "Normal exposure", unit: "s", range: 0.1...60, step: 0.1, width: 140))
                field("Bottom exposure", DragNumberField(value: $bottomExposure, label: "Bottom exposure", unit: "s", range: 1...200, step: 1, width: 140))
                field("Bottom layers", DragNumberField(value: $bottomLayers, label: "Bottom layers", unit: "", range: 1...50, step: 1, width: 140))
                if defaultTransitions != nil {
                    field("Transition layers", DragNumberField(value: $transitionLayers, label: "Transition layers", unit: "", range: 0...30, step: 1, width: 140))
                        .help("Layers after the bottom ones that step evenly down to the normal exposure.")
                }
            }
            if let problem { Text(problem).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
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
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || (!bases.isEmpty && baseID.isEmpty))
            }
        }
        // As wide as the settings column (130 label + 12 + 140 field) plus padding, so the name, picker and Save end
        // where the number fields do. Long preset names end in "…" in the closed picker.
        .padding(28).frame(width: 130 + 12 + 140 + 2 * 28)
        .onAppear {
            let start = editing ?? workspace.material
            if let editing { name = editing.resin }
            if let start {
                layerHeight = start.layerHeight; exposure = start.exposure; bottomExposure = start.bottomExposure
                bottomLayers = Double(start.bottomLayers); transitionLayers = Double(start.transitionLayers)
            } else if let defaultTransitions {
                transitionLayers = Double(defaultTransitions)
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

    private func save() {
        let base = bases.first { $0.id == baseID }
        let resin = MaterialProfile.custom(id: editing?.id ?? "custom:" + UUID().uuidString,
                                           name: name.trimmingCharacters(in: .whitespaces), printer: workspace.printerKey,
                                           layerHeight: layerHeight, exposure: exposure, bottomExposure: bottomExposure,
                                           bottomLayers: Int(bottomLayers.rounded()),
                                           transitionLayers: defaultTransitions != nil ? Int(transitionLayers.rounded()) : 0, base: base)
        do { _ = try PP1Writer.LayerSettings(preset: resin) } catch { problem = error.localizedDescription; return }
        workspace.saveCustomResin(resin); dismiss()
    }
}
