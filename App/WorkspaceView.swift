import SwiftUI
import ResinroomCore
import UniformTypeIdentifiers

struct WorkspaceView: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var printers: PrinterStore
    @ObservedObject var preview: PrintPreview
    @State private var importUnit: ImportUnit = .millimeters
    @State private var objectsPanelExpanded = false
    private let accent = AppTheme.accent

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: 14) {
                HeaderPrinterControl(store: printers,printer: printers.link)
                    .padding(.leading,76)
                Spacer()
                if workspace.tab == .prepare {
                Button(action: workspace.chooseImport) {
                    Label("Import model", systemImage: "plus")
                        .font(.system(size:13))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .foregroundStyle(.primary)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                    .buttonStyle(.plain)
                    .opacity(workspace.busyMessage == nil ? 1 : 0.5)
                    .disabled(workspace.busyMessage != nil)
                }
                if workspace.tab == .preview {
                Button {} label: {
                    Label("Send to printer",systemImage: "paperplane")
                        .font(.system(size:13))
                        .padding(.horizontal,16).padding(.vertical,10)
                        .foregroundStyle(.primary)
                        .background(Color.white.opacity(0.08),in: RoundedRectangle(cornerRadius: 12,style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }.buttonStyle(.plain).disabled(true).opacity(0.5)
                    .help("Wireless file transfer is not implemented yet. Export a full-resolution print file with File → Export Print File.")
                }
                }
                workspaceTabs
            }.padding(.horizontal, 22).frame(height: 56)
                .background(WindowDragArea())
            Divider()
            if workspace.tab == .device {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        Text("Device").font(.largeTitle.bold())
                        PrinterStatusView(store: printers, printer: printers.link, accent: accent)
                    }.padding(32).frame(maxWidth: 600, alignment: .leading)
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else if workspace.tab == .preview {
                PrintPreviewView(preview: preview,workspace: workspace)
            } else {
                ZStack {
                    // The scene and docked controls share a stable canvas layout.
                    // The inset content projection preserves camera framing and control positions.
                    MetalViewport(workspace: workspace,
                                  contentInsets: NSEdgeInsets(top: 41,left: 281,bottom: 0,right: objectsPanelExpanded ? 221 : 0))
                    HStack(spacing: 0) {
                        inspector.frame(width: 280).background(AppTheme.background)
                        Divider().frame(width: 1)
                        VStack(spacing: 0) {
                            toolStrip.background(AppTheme.background)
                            Divider().frame(height: 1)
                            ZStack {
                                Color.clear.allowsHitTesting(false)
                                if workspace.objects.isEmpty && workspace.busyMessage == nil {
                                    VStack(spacing: 14) {
                                        Image(systemName: "square.stack.3d.up").font(.system(size: 38, weight: .light)).foregroundStyle(accent)
                                        Text("Start with a model").font(.system(size: 25, weight: .medium))
                                        Text("Drop an STL, OBJ, FBX, or STEP model").foregroundStyle(.secondary)
                                        HStack {
                                            Button("Choose file…", action: workspace.chooseImport)
                                            Button("Try a sample", action: workspace.sample)
                                        }
                                    }.padding(32).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                }
                                if let tool = workspace.transformPanel,
                                   !workspace.selection.isEmpty, workspace.busyMessage == nil {
                                    QuickTransformPanel(workspace:workspace,tool:tool)
                                        .padding(16).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomLeading)
                                }
                                if workspace.tool != .select, !workspace.selection.isEmpty, workspace.busyMessage == nil {
                                    TransformKeyGuide(tool:workspace.tool,instant:workspace.instantTransformActive,
                                                      panelOpen:workspace.transformPanel != nil)
                                        .padding(20).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomTrailing)
                                        .allowsHitTesting(false)
                                }
                                if let message = workspace.busyMessage {
                                    HStack(spacing: 12) {
                                        ProgressView().controlSize(.small)
                                        Text(message)
                                        if message.hasPrefix("Importing") || message.hasPrefix("Slicing") || message.hasPrefix("Auto-preparing") { Button("Cancel", action: workspace.cancelJob) }
                                    }.padding(16).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom, 50)
                                }
                            }.frame(maxWidth: .infinity,maxHeight: .infinity)
                        }
                        if objectsPanelExpanded {
                            Divider().frame(width: 1)
                            sidebar.frame(width: 220).background(AppTheme.background)
                        }
                    }
                }
            }
        }

        .task(id: workspace.tab == .preview ? workspace.plateRevision.uuidString : "") {
            if workspace.tab == .preview && !workspace.showExternalPrint {
                preview.slicePlate(objects: workspace.objects, material: workspace.material,
                                   settings: workspace.generateSupports ? workspace.supportSettings : nil,
                                   revision: workspace.plateRevision)
            }
        }
        .background(AppTheme.background)
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            guard workspace.busyMessage == nil, workspace.pendingImport == nil, !providers.isEmpty else { return false }
            Task { @MainActor in
                var urls: [URL] = []
                for provider in providers {
                    let url: URL? = await withCheckedContinuation { continuation in
                        _ = provider.loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
                    }
                    if let url { urls.append(url) }
                }
                guard urls.count == providers.count else { workspace.errorMessage = "Some dropped files couldn’t be read. Try Import model to choose them."; return }
                workspace.requestImports(urls)
            }
            return true
        }
        .sheet(isPresented: Binding(get: { workspace.pendingImport != nil }, set: { if !$0 { workspace.skipPendingImport() } }), onDismiss: workspace.importUnitDialogDismissed) {
            VStack(alignment: .leading, spacing: 18) {
                Text("Choose model units").font(.title2.bold())
                Text(workspace.pendingImport?.lastPathComponent ?? "").foregroundStyle(.secondary)
                Text("STL and OBJ don’t reliably specify units. Choose the units used when this file was exported.").fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    Text("Source units")
                    NeutralDropdown(selection: Binding(get: { importUnit.rawValue },
                                                       set: { if let unit = ImportUnit(rawValue: $0) { importUnit = unit } }),
                                    options: ImportUnit.allCases.map { DropdownOption($0.rawValue) },label: "Source units")
                }
                HStack {
                    Spacer()
                    Button("Cancel", action: workspace.skipPendingImport).keyboardShortcut(.cancelAction)
                        .buttonStyle(NeutralButtonStyle())
                    Button("Import") { if let url = workspace.pendingImport { workspace.importModel(url: url, unit: importUnit) } }
                        .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                }
            }.padding(28).frame(width: 400)
        }
        .onDeleteCommand(perform: workspace.deleteFromKeyboard)
        .alert("Resinroom", isPresented: Binding(get: { workspace.errorMessage != nil }, set: { if !$0 { workspace.errorMessage = nil } })) {
            Button("OK") { workspace.errorMessage = nil }
        } message: { Text(workspace.errorMessage ?? "") }
    }

    private var workspaceTabs: some View {
        HStack(spacing: 4) {
            ForEach(WorkspaceTab.allCases) { tab in
                Button {
                    // Finish native field editing before Prepare's controls are removed.
                    NSApp.keyWindow?.makeFirstResponder(nil)
                    workspace.tab = tab
                } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 72)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 7)
                        .foregroundStyle(workspace.tab == tab ? Color.white : Color.secondary)
                        .background(workspace.tab == tab ? accent : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(workspace.tab == tab ? .isSelected : [])
            }
        }
        .padding(6)
        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .animation(.easeInOut(duration: 0.15), value: workspace.tab)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Workspace")
    }

    private var toolStrip: some View {
        HStack(spacing: 12) {
            Picker("Tool", selection: $workspace.tool) {
                ForEach(TransformTool.allCases) { tool in
                    Image(systemName: tool.symbol).help("\(tool.rawValue) (\(tool.key)) · Tab cycles tools").tag(tool)
                }
            }.pickerStyle(.segmented).labelsHidden().fixedSize()
            if !workspace.selection.isEmpty {
                if workspace.tool != .scale {
                Divider().frame(height: 20)
                if let object = workspace.selected, workspace.transformPanel == nil {
                    TransformBar(object: object, tool: workspace.tool, apply: workspace.apply).id(object.id)
                } else {
                    Text("\(workspace.selection.count) parts selected · drag the handles to transform them together")
                        .font(.caption).foregroundStyle(.secondary)
                }
                }
                Divider().frame(height: 20)
                Button(action: workspace.center) { Image(systemName: "align.horizontal.center") }.help("Center selection on plate")
                Button(action: workspace.drop) { Image(systemName: "arrow.down.to.line") }.help("Drop each selected part to the plate")
            }
            Spacer(minLength: 0)
                Button(action: workspace.arrange) { Label("Arrange", systemImage: "square.grid.3x3") }
                    .help("Arrange all parts with 5 mm spacing and a 3 mm edge margin; preserve orientations and drop to plate.")
                    .disabled(workspace.objects.isEmpty || workspace.busyMessage != nil)
            Button(action: workspace.autoPrepare) { Label("Auto-prepare",systemImage: "wand.and.stars") }
                .help("Suggest orientations for all parts, arrange with space for support bases, and generate supports using your current settings. Undo restores the previous setup.")
                .disabled(workspace.objects.isEmpty || workspace.busyMessage != nil)
            if !objectsPanelExpanded { objectsPanelToggle }
        }
        .disabled(workspace.busyMessage != nil)
        .padding(.horizontal, 12).frame(height: 40)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("OBJECTS").font(.caption.bold()).tracking(1.5)
                Spacer()
                objectsPanelToggle
            }.padding(.horizontal, 12).frame(height: 40)
            Divider()
            List(selection: $workspace.selection) {
                ForEach(workspace.objects) { object in
                    HStack(spacing: 10) {
                        Image(systemName: "cube").foregroundStyle(workspace.selection.contains(object.id) ? accent : .secondary)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(object.name).lineLimit(1)
                            Text("\(object.mesh.triangleCount.formatted()) triangles").font(.caption2).foregroundStyle(.secondary)
                        }
                        if !BuildPlate.contains(object.worldBounds) { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).help("Outside build volume") }
                    }.padding(.vertical, 5).tag(object.id)
                }
            }.listStyle(.sidebar).scrollContentBackground(.hidden)
                .onDeleteCommand(perform: workspace.deleteFromKeyboard)
            Divider()
            HStack {
                Button(action: workspace.duplicate) { Image(systemName: "plus.square.on.square") }.help("Duplicate selected into nearby free space (⌘D)")
                Button(action: workspace.deleteSelection) { Image(systemName: "trash") }.help("Delete selected (Delete / Backspace)")
                Spacer()
            }.disabled(workspace.selection.isEmpty || workspace.busyMessage != nil).padding(12)
        }
    }

    private var objectsPanelToggle: some View {
        Button { objectsPanelExpanded.toggle() } label: {
            Image(systemName: "sidebar.right").font(.system(size: 16))
                .frame(width: 28, height: 28).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(.primary)
            .help(objectsPanelExpanded ? "Hide objects" : "Show objects")
            .accessibilityLabel("Objects panel")
            .accessibilityValue(objectsPanelExpanded ? "Expanded" : "Collapsed")
    }

    private var materialOptions: [DropdownOption] {
        var options = [DropdownOption("", workspace.isLoadingMaterials ? "Loading materials…" : "Select material")]
        if let saved = workspace.material, !workspace.materials.contains(where: { $0.id == saved.id }) {
            options.append(DropdownOption(saved.id, saved.label + " (saved)"))
        }
        options += workspace.materials.map { DropdownOption($0.id, $0.label) }
        return options
    }

    private var inspector: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if workspace.tab == .prepare {
                PrintSettingsCard {
                    Text("Material")
                } content: {
                VStack(alignment: .leading, spacing: 10) {
                    NeutralDropdown(selection: Binding(get: { workspace.material?.id ?? "" }, set: workspace.selectMaterial),
                                    options: materialOptions, label: "Material",fontSize:11)
                        .disabled(workspace.isLoadingMaterials)
                    if let profile = workspace.material {
                        Text(profile.resin).font(.subheadline.bold())
                        LabeledContent("Layer height", value: "\(profile.layerHeight.formatted()) mm")
                        LabeledContent("Normal exposure", value: "\(profile.exposure.formatted()) s")
                        LabeledContent("Bottom exposure", value: "\(profile.bottomExposure.formatted()) s")
                        LabeledContent("Bottom layers", value: "\(profile.bottomLayers)")
                        LabeledContent("Temperature", value: "\(profile.temperature.formatted()) °C")
                        LabeledContent("Film", value: profile.film)
                        Text("Workshop \(profile.sourceVersion) · \(profile.sourceHash.prefix(10))").foregroundStyle(.secondary)
                        Text("Imported baseline, not calibrated. Preserved with this project; not applied to a printer.")
                            .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    }
                    if let message = workspace.materialLibraryError {
                        Text(message).foregroundStyle(.secondary)
                    }
                }.font(.caption)
                }
                SupportSettingsView(workspace: workspace)
                }


            }.padding(12).disabled(workspace.busyMessage != nil)
        }
    }
}

private struct PrintSettingsCard<Header: View, Content: View>: View {
    let header: Header
    let content: Content
    init(@ViewBuilder header: () -> Header, @ViewBuilder content: () -> Content) {
        self.header = header()
        self.content = content()
    }
    var body: some View {
        VStack(spacing: 0) {
            header
                .font(.system(size: 13, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal,12).padding(.top,14).padding(.bottom,6)
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
        }
        .background(AppTheme.panelBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Geometry diagnostics share Preview’s right-hand details panel.
struct PreviewModelChecks: View {
    @ObservedObject var workspace: Workspace

    var body: some View {
        PreviewDetailsSection("Model checks") {
            ForEach(Array(workspace.objects.enumerated()), id: \.element.id) { index, object in
                if index > 0 { Divider().overlay(AppTheme.propertySeparator) }
                VStack(alignment: .leading, spacing: 8) {
                    Button { workspace.select(object.id) } label: {
                        HStack {
                            Image(systemName: "cube")
                            Text(object.name).font(.system(size: 12,weight: .semibold)).lineLimit(2)
                            Spacer(minLength: 0)
                            if workspace.selection.contains(object.id) {
                                Image(systemName: "checkmark").foregroundStyle(.secondary)
                            }
                        }.foregroundStyle(.primary).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Text("\(object.worldBounds.size.x.formatted(.number.precision(.fractionLength(2)))) × \(object.worldBounds.size.y.formatted(.number.precision(.fractionLength(2)))) × \(object.worldBounds.size.z.formatted(.number.precision(.fractionLength(2)))) mm")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                    if !BuildPlate.contains(object.worldBounds) {
                        Label("Outside build volume",systemImage: "exclamationmark.triangle")
                    }
                    if let report = workspace.inspections[object.mesh.id] {
                        Label(report.hasEdgeIssues ? "Edge issues found" : "No edge issues found",
                              systemImage: report.hasEdgeIssues ? "exclamationmark.triangle" : "checkmark.circle")
                            .foregroundStyle(report.hasEdgeIssues ? Color.primary : Color.green)
                        if workspace.selection.contains(object.id) {
                            Divider().overlay(AppTheme.propertySeparator)
                            LabeledContent("Open edges",value: report.boundaryEdges.formatted())
                            LabeledContent("Non-manifold edges",value: report.nonManifoldEdges.formatted())
                            LabeledContent("Winding conflicts",value: report.inconsistentEdges.formatted())
                            LabeledContent("Connected shells",value: report.shells.formatted())
                        }
                    } else {
                        Text(workspace.inspectionMessages[object.mesh.id] ?? "Checking mesh…").foregroundStyle(.secondary)
                    }
                }.padding(.vertical,2)
            }
            Divider().overlay(AppTheme.propertySeparator)
            Text("Checks exact-coordinate edge connectivity. Self-intersections and resin traps are not checked. Layer island checks are separate.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }
}

/// Contextual key legend; intentionally noninteractive so it never intercepts transforms.
private struct TransformKeyGuide: View {
    let tool: TransformTool
    let instant: Bool
    let panelOpen: Bool
    var body: some View {
        VStack(alignment:.leading,spacing:7) {
            hint("X","X axis")
            hint("Y","Y axis")
            hint("Z","Z axis")
            if tool != .rotate { hint("⇧ XYZ","Plane constraint") }
            hint(tool == .move ? "G" : (tool == .rotate ? "R" : "S"),
                 !instant && !panelOpen ? "Open controls" : (tool == .scale ? "Uniform scale" : "Screen space"))
            if instant {
                hint("0–9","Enter value")
                hint("↵","Confirm")
            }
            if instant || panelOpen { hint("Esc",instant ? "Cancel" : "Close controls") }
        }.font(.system(size:11)).foregroundStyle(.secondary)
    }
    private func hint(_ key: String,_ title: String) -> some View {
        HStack(spacing:8) {
            Text(key).font(.system(size:10,weight:.medium,design:.monospaced))
                .frame(width:42,height:20).background(Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:5))
            Text(title)
        }
    }
}

/// Non-modal tool controls; repeating its shortcut starts the existing modal transform.
private struct QuickTransformPanel: View {
    @ObservedObject var workspace: Workspace
    let tool: TransformTool
    private var key: String { tool == .move ? "G" : (tool == .rotate ? "R" : "S") }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text(tool.rawValue).font(.system(size:13,weight:.semibold))
                Spacer()
                Button {
                    NSApp.keyWindow?.makeFirstResponder(nil)
                    workspace.transformPanel = nil
                } label: { Image(systemName:"xmark").font(.system(size:10,weight:.semibold)) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Close transform panel (Esc)")
                    .opacity(workspace.instantTransformActive ? 0 : 1).disabled(workspace.instantTransformActive)
            }
            if workspace.instantTransformActive {
                Text("\(tool == .move ? "Distance" : (tool == .rotate ? "Angle" : "Scale factor")) · \(workspace.transformConstraint)")
                    .font(.system(size:11)).foregroundStyle(.secondary)
                if let value = workspace.transformReadout {
                    switch value {
                    case .move(let delta):
                        HStack(spacing:8) {
                            ForEach(0..<3) { axis in
                                VStack(alignment:.leading,spacing:4) {
                                    Text(["X","Y","Z"][axis]).font(.system(size:10)).foregroundStyle(.secondary)
                                    readout(delta[axis],unit:"mm")
                                }
                            }
                        }
                    case .rotate(let radians): readout(radians*180 / .pi,unit:"°")
                    case .scale(let factor):
                        let factors = SIMD3<Float>(repeating:1)+workspace.transformMask*(factor-1)
                        HStack(spacing:8) {
                            ForEach(0..<3) { axis in
                                VStack(alignment:.leading,spacing:4) {
                                    Text(["X","Y","Z"][axis]).font(.system(size:10)).foregroundStyle(.secondary)
                                    readout(factors[axis],unit:"×")
                                }
                            }
                        }
                    }
                } else { Text("Enter a valid value").font(.system(size:12)).foregroundStyle(.secondary) }
            } else if let object = workspace.selected {
                Text(tool == .move ? "Position · mm" : (tool == .rotate ? "Rotation · degrees" : "Scale · percent"))
                    .font(.system(size:11)).foregroundStyle(.secondary)
                TransformBar(object:object,tool:tool,apply:workspace.apply).id(object.id)
            } else {
                Text("\(workspace.selection.count) parts selected").font(.system(size:12))
                Text("Use the gizmo to transform the group, or press \(key) again for free movement.")
                    .font(.system(size:11)).foregroundStyle(.secondary)
            }
            Divider().overlay(AppTheme.propertySeparator)
            Text(workspace.instantTransformActive ? "Type a value · Enter to confirm · Esc to cancel" : "Press X / Y / Z for an axis, or \(key) for free \(tool.rawValue.lowercased())")
                .font(.system(size:11)).foregroundStyle(.secondary)
        }.padding(14).frame(width:320,alignment:.leading)
            .background(AppTheme.panelBackground,in:RoundedRectangle(cornerRadius:12))
            .overlay { RoundedRectangle(cornerRadius:12).strokeBorder(AppTheme.propertySeparator,lineWidth:1).allowsHitTesting(false) }
    }
    private func readout(_ number: Float,unit: String) -> some View {
        Text("\(number.formatted(.number.precision(.fractionLength(2)))) \(unit)")
            .font(.system(size:12,weight:.medium,design:.monospaced)).monospacedDigit()
            .frame(maxWidth:.infinity,alignment:.trailing).padding(.horizontal,8).padding(.vertical,7)
            .background(AppTheme.panelInputBackground,in:RoundedRectangle(cornerRadius:7))
    }

}

struct TransformBar: View {
    let object: SceneObject
    let tool: TransformTool
    let apply: (Transform) -> Void
    var body: some View {
        HStack(spacing: 8) {
            switch tool {
            case .select, .move: vector(\.position, unit: "mm")
            case .rotate: vector(\.rotation, unit: "°")
            case .scale:
                HStack(spacing:8) {
                    ForEach(0..<3) { axis in
                        HStack(spacing:3) {
                            Text(["X","Y","Z"][axis]).font(.system(size:10,weight:.bold))
                                .foregroundStyle([Color.red,.green,.blue][axis])
                            field(object.transform.worldAxisScale[axis]*100) { value in
                                let current = object.transform.worldAxisScale[axis]
                                var factors = SIMD3<Float>(repeating:1)
                                factors[axis] = value/100/current
                                apply(object.transform.scaled(by:factors,about:object.worldBounds.center))
                            }
                        }
                    }
                    Text("%").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
    private func vector(_ path: WritableKeyPath<Transform, SIMD3<Float>>, unit: String) -> some View {
        HStack(spacing: 8) {
            ForEach(0..<3) { axis in
                HStack(spacing: 3) {
                    Text(["X","Y","Z"][axis]).font(.system(size: 10, weight: .bold)).foregroundStyle([Color.red,.green,.blue][axis])
                    field(object.transform[keyPath: path][axis]) { value in
                        var next = object.transform; next[keyPath: path][axis] = value; apply(next)
                    }
                }
            }
            Text(unit).font(.caption).foregroundStyle(.secondary)
        }
    }
    private func field(_ value: Float, commit: @escaping (Float) -> Void) -> some View {
        CommitTransformField(value: value,commit: commit)
            .padding(.horizontal,6).frame(width:64,height:22)
            .background(AppTheme.controlBackground,in: RoundedRectangle(cornerRadius:7))
    }
}

/// Commit a complete number when editing ends, including Tab/click focus changes.
private struct CommitTransformField: NSViewRepresentable {
    let value: Float
    let commit: (Float) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.isBezeled = false; field.drawsBackground = false
        field.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        field.textColor = .labelColor; field.focusRingType = .exterior
        field.delegate = context.coordinator
        field.target = context.coordinator; field.action = #selector(Coordinator.submit(_:))
        field.stringValue = value.formatted(.number.precision(.fractionLength(0...2)))
        field.setContentCompressionResistancePriority(.defaultLow,for: .horizontal)
        return field
    }
    func updateNSView(_ field: NSTextField,context: Context) {
        context.coordinator.parent = self
        // Keep incomplete numbers (minus sign, decimal point, etc.) intact while typing.
        if field.currentEditor() == nil {
            field.stringValue = value.formatted(.number.precision(.fractionLength(0...2)))
        }
    }
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: CommitTransformField
        var dirty = false
        init(_ parent: CommitTransformField) { self.parent = parent }
        func controlTextDidChange(_ notification: Notification) { dirty = true }
        func finish(_ field: NSTextField) {
            guard dirty else { return }
            dirty = false
            let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let number = try? Float(text,format: .number), number.isFinite else {
                field.stringValue = parent.value.formatted(.number.precision(.fractionLength(0...2)))
                return
            }
            guard number != parent.value else { return }
            // Set the local value first so Enter followed by focus loss commits only once.
            let commit = parent.commit
            parent = CommitTransformField(value: number,commit: commit)
            commit(number)
        }
        func controlTextDidEndEditing(_ notification: Notification) {
            if let field = notification.object as? NSTextField { finish(field) }
        }
        @objc func submit(_ field: NSTextField) {
            finish(field)
            field.window?.makeFirstResponder(nil)
        }
        func control(_ control: NSControl,textView: NSTextView,doCommandBy command: Selector) -> Bool {
            guard command == #selector(NSResponder.cancelOperation(_:)), let field = control as? NSTextField else { return false }
            dirty = false
            field.stringValue = parent.value.formatted(.number.precision(.fractionLength(0...2)))
            field.window?.makeFirstResponder(nil)
            return true
        }
    }
}

/// Persistent printer context across Prepare, Preview and Device.
struct HeaderPrinterControl: View {
    @ObservedObject var store: PrinterStore
    @ObservedObject var printer: PrinterLink
    @State private var showingDetails = false
    var body: some View {
        Button {
            NSApp.keyWindow?.makeFirstResponder(nil)
            showingDetails.toggle()
        } label: {
            HStack(spacing:8) {
                PrinterStatusBadge(printer:printer,compact:true)
                Text(store.selected?.name ?? "Photon P1")
                    .font(.system(size:13)).lineLimit(1)
                    .truncationMode(.middle).frame(maxWidth:130,alignment:.leading)
                Image(systemName:"chevron.down").font(.system(size:10,weight:.semibold)).foregroundStyle(.secondary)
            }.padding(.horizontal,16).padding(.vertical,10)
                .background(Color.white.opacity(0.08),in:RoundedRectangle(cornerRadius:12,style:.continuous))
                .contentShape(RoundedRectangle(cornerRadius:12,style:.continuous))
        }.buttonStyle(.plain)
            .help("Printer details and connection status")
            .accessibilityLabel("\(store.selected?.name ?? "Photon P1"), \(printer.statusText). Printer details")
            .popover(isPresented:$showingDetails,arrowEdge:.bottom) {
                VStack(alignment:.leading,spacing:14) {
                    if store.selected == nil {
                        Text("Photon P1").font(.system(size:14,weight:.semibold))
                        Text(PrinterModel.photonP1.details).font(.system(size:12)).foregroundStyle(.secondary)
                    }
                    PrinterStatusView(store:store,printer:printer,accent:AppTheme.accent)
                }.padding(18).frame(width:340).preferredColorScheme(.dark)
            }
    }
}

struct PrinterStatusView: View {
    @ObservedObject var store: PrinterStore
    @ObservedObject var printer: PrinterLink
    let accent: Color
    @State private var sheet: PrinterSheet.Mode?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let selected = store.selected {
                HStack {
                    Menu {
                        ForEach(store.printers) { p in
                            Button { store.select(p.id, connect: p.autoConnect) } label: {
                                if p.id == selected.id { Label(p.name, systemImage: "checkmark") } else { Text(p.name) }
                            }
                        }
                        Divider()
                        Button("Add Printer…") { sheet = .add }
                        Button("Edit \(selected.name)…") { sheet = .edit(selected) }
                    } label: { Label(selected.name, systemImage: "printer").font(.headline) }
                    .menuStyle(.borderlessButton).fixedSize()
                    Spacer()
                }
                Text("\(selected.model.details) · \(selected.host)").font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 7) {
                    Circle().fill(dotColor).frame(width: 7, height: 7)
                    Text(printer.statusText).font(.caption.bold()).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if printer.phase == .off { Button("Connect", action: store.connect).controlSize(.small) }
                    else { Button("Disconnect", action: store.disconnect).controlSize(.small) }
                }
                if printer.phase == .online {
                    Group {
                        if let temperature = printer.resinTemperature {
                            LabeledContent("Resin temperature", value: "\(temperature.formatted(.number.precision(.fractionLength(1)))) °C")
                        }
                        ForEach(printer.printFields.keys.sorted(), id: \.self) { key in
                            LabeledContent(key.replacingOccurrences(of: "_", with: " ").capitalized, value: printer.printFields[key] ?? "")
                        }
                        if let date = printer.lastUpdate {
                            Text("Updated \(date.formatted(date: .omitted, time: .standard))").foregroundStyle(.secondary)
                        }
                    }.font(.caption)
                }
                Text("Live status is read-only. Resinroom doesn’t send jobs or control the printer yet.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Label("No printer", systemImage: "printer").font(.headline).foregroundStyle(.secondary)
                Text("Add your printer to see its live status here.").font(.caption).foregroundStyle(.secondary)
                Button { sheet = .add } label: { Label("Add Printer…", systemImage: "plus") }
                    .buttonStyle(.borderedProminent).tint(accent).foregroundStyle(.white)
            }
        }
        .sheet(item: $sheet) { mode in PrinterSheet(store: store, mode: mode, accent: accent) }
    }
    private var dotColor: Color {
        switch printer.phase {
        case .online: accent
        case .connecting: .yellow
        case .failed: .orange
        case .off: .secondary
        }
    }
}

/// Add or edit a printer: choose the model, then follow the LAN Mode instructions and enter its IP.
struct PrinterSheet: View {
    enum Mode: Identifiable {
        case add, edit(PrinterConfig)
        var id: String { if case .edit(let p) = self { return p.id.uuidString }; return "add" }
    }
    @ObservedObject var store: PrinterStore
    let mode: Mode
    let accent: Color
    @Environment(\.dismiss) private var dismiss
    @State private var model: PrinterModel?
    @State private var name = ""
    @State private var host = ""
    @State private var confirmRemove = false

    private var editing: PrinterConfig? { if case .edit(let p) = mode { return p }; return nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(editing == nil ? "Add a printer" : "Edit printer").font(.title2.bold())
            if let model {
                HStack(spacing: 10) {
                    Image(systemName: "printer").font(.title2).foregroundStyle(accent)
                    VStack(alignment: .leading) { Text(model.rawValue).font(.headline); Text(model.details).font(.caption).foregroundStyle(.secondary) }
                    Spacer()
                    if editing == nil { Button("Change") { self.model = nil } }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("On the printer").font(.headline)
                    Text("1. Open Settings → Network and turn on **LAN Mode**.")
                    Text("2. Note the IP address shown under LAN Mode (or Settings → Network → IP).")
                    Text("LAN Mode stops the Anycubic cloud app from reaching the printer until you turn it off again.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                TextField("Name", text: $name).textFieldStyle(.roundedBorder)
                TextField("IP address, e.g. 192.168.1.50", text: $host).textFieldStyle(.roundedBorder).onSubmit(commit)
                if !host.isEmpty, let problem = PrinterStore.validate(host: host) { Text(problem).font(.caption).foregroundStyle(.orange) }
            } else {
                Text("Choose your printer").font(.headline)
                ForEach(PrinterModel.allCases) { candidate in
                    Button { model = candidate; if name.isEmpty { name = candidate.defaultName } } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "printer").font(.title2).foregroundStyle(accent)
                            VStack(alignment: .leading) { Text(candidate.rawValue).font(.headline); Text(candidate.details).font(.caption).foregroundStyle(.secondary) }
                            Spacer(); Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }.padding(12).background(.quaternary, in: RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                Text("More printers will be added later.").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                if let editing {
                    Button("Remove Printer", role: .destructive) { confirmRemove = true }
                        .confirmationDialog("Remove \(editing.name)?", isPresented: $confirmRemove) {
                            Button("Remove", role: .destructive) { store.remove(editing.id); dismiss() }
                        } message: { Text("Resinroom forgets this printer. Nothing on the printer changes.") }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(editing == nil ? "Add" : "Save", action: commit).keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                    .disabled(model == nil || PrinterStore.validate(host: host) != nil)
            }
        }
        .padding(28).frame(width: 460)
        .onAppear {
            if let editing { model = editing.model; name = editing.name; host = editing.host }
        }
    }

    private func commit() {
        guard let model, PrinterStore.validate(host: host) == nil else { return }
        if var printer = editing {
            printer.name = name.trimmingCharacters(in: .whitespaces).isEmpty ? model.defaultName : name
            printer.host = host.trimmingCharacters(in: .whitespaces); store.update(printer)
        } else { store.add(model: model, name: name, host: host) }
        dismiss()
    }
}

/// One support switch controls both the viewport and print output. Diameters are shown; radii are stored.
struct SupportSettingsView: View {
    @ObservedObject var workspace: Workspace
    var body: some View {
        PrintSettingsCard {
            HStack {
                Text("Supports")
                Spacer()
                Toggle("Supports", isOn: $workspace.generateSupports)
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    .tint(AppTheme.accent)
            }
        } content: {
            VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 14) {
            HStack {
                Text("Preset")
                Spacer(minLength: 12)
                NeutralDropdown(selection: Binding(get: { workspace.supportSettings.preset?.rawValue ?? "Custom" },
                                                   set: { name in if let preset = SLASupports.Settings.Preset(rawValue: name) {
                                                       var settings = SLASupports.Settings(preset: preset)
                                                       settings.padBevel = workspace.supportSettings.padBevel
                                                       workspace.supportSettings = settings
                                                   } }),
                                options: SLASupports.Settings.Preset.allCases.map { DropdownOption($0.rawValue) }
                                    + (workspace.supportSettings.preset == nil ? [DropdownOption("Custom")] : []),
                                label: "Support preset",fontSize:11).frame(width: 104)
            }
            groupDivider
            VStack(spacing: 8) {
                field("Tip diameter", \.tipRadius, unit: "mm", scale: 2)
                field("Pillar diameter", \.pillarRadius, unit: "mm", scale: 2)
                field("Spacing", \.spacing, unit: "mm")
                field("Lift above pad", \.elevation, unit: "mm")
                field("Overhang angle", \.overhangAngle, unit: "°")
                    .help("Downward faces up to this angle use full support density. Steeper faces retain more widely spaced contacts.")
            }
            groupDivider
            VStack(spacing: 12) {
            HStack {
                Text("Brace tall pillars")
                Spacer()
                Toggle("Brace tall pillars", isOn: $workspace.supportSettings.bracing)
                    .labelsHidden().toggleStyle(.switch).controlSize(.mini)
            }
            HStack {
                Text("Scraper edge")
                Spacer()
                Toggle("Scraper edge",isOn: $workspace.supportSettings.padBevel)
                    .labelsHidden().toggleStyle(.switch).controlSize(.mini)
            }.help("Tapers the solid pad toward its bottom to provide a small removal lip. Preserves the upper support footprint and the footing under each pillar.")
            }
            }.disabled(!workspace.generateSupports)
            if let message = workspace.supportMessage {
                groupDivider
                Text(message).font(.system(size: 11))
                    .foregroundStyle(workspace.supportSettings.isValid ? Color.secondary : Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            }.font(.caption)
        }
    }
    private var groupDivider: some View {
        Rectangle().fill(AppTheme.propertySeparator).frame(height:1)
    }
    private func field(_ label: String, _ path: WritableKeyPath<SLASupports.Settings, Double>, unit: String, scale: Double = 1) -> some View {
        HStack {
            Text(label)
            Spacer(minLength: 12)
            SupportNumberInput(value: Binding(get: { workspace.supportSettings[keyPath: path] * scale },
                                               set: { workspace.supportSettings[keyPath: path] = $0 / scale }),
                               label: label,unit:unit)
        }
    }
}


private struct SupportNumberInput: View {
    @Binding var value: Double
    let label: String
    let unit: String
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing:4) {
            TextField("",value:$value,format:.number.precision(.fractionLength(0...2)))
                .textFieldStyle(.plain).multilineTextAlignment(.trailing)
                .foregroundStyle(.white).focused($focused).accessibilityLabel(label)
            Text(unit).font(.system(size:10)).foregroundStyle(.secondary)
                .frame(width:20,alignment:.trailing).allowsHitTesting(false)
        }.padding(.horizontal,8).frame(width:104,height:26)
            .modifier(PanelInputSurface(focused:focused))
    }
}


struct PrinterStatusBadge: View {
    @ObservedObject var printer: PrinterLink
    var compact = false
    private var color: Color {
        switch printer.phase {
        case .off: .secondary
        case .connecting: .yellow
        case .failed: .orange
        case .online: printer.workState == nil || ["free","idle"].contains(printer.workState ?? "") ? AppTheme.accent : .yellow
        }
    }
    private var title: String {
        switch printer.phase {
        case .off, .failed: "Offline"
        case .connecting: "Connecting"
        case .online: printer.workState == nil ? "Online" : printer.statusText
        }
    }
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6,height: 6)
            if !compact { Text(title).lineLimit(1) }
        }.font(.system(size: 10,weight: .medium))
            .foregroundStyle(color).padding(.horizontal,compact ? 0 : 7).padding(.vertical,compact ? 0 : 4)
            .background(color.opacity(compact ? 0 : 0.1),in: Capsule())
            .help(printer.statusText)
            .accessibilityLabel("Printer status: \(title)")
    }
}
