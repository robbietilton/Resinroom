import SwiftUI
import ResinroomCore
import UniformTypeIdentifiers

struct WorkspaceView: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var printers: PrinterStore
    @ObservedObject var preview: PrintPreview
    @State private var importUnit: ImportUnit = .millimeters
    @State private var objectsPanelExpanded = false
    @State private var hoveredTab: WorkspaceTab?
    @ObservedObject private var shortcuts = ShortcutSettings.shared
    private let accent = AppTheme.accent

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: 14) {
                HeaderPrinterControl(store: printers,printer: printers.link)
                    .padding(.leading,60)
                Spacer()
                if workspace.tab == .prepare {
                Button(action: workspace.chooseImport) {
                    Label("Import model", systemImage: "plus")
                        .font(.system(size:13))
                        .padding(.horizontal, 16)
                        .frame(height:HeaderControlMetrics.height)
                        .foregroundStyle(.primary)
                        .contentShape(RoundedRectangle(cornerRadius: HeaderControlMetrics.cornerRadius, style: .continuous))
                }
                    .buttonStyle(SurfaceButtonStyle(background:Color.white.opacity(0.08),cornerRadius:HeaderControlMetrics.cornerRadius))
                    .opacity(workspace.busyMessage == nil ? 1 : 0.5)
                    .disabled(workspace.busyMessage != nil)
                }
                if workspace.tab == .device {
                    HeaderCameraControl(printer:printers.link)
                }
                if workspace.tab == .preview {
                Button {} label: {
                    Label("Send to printer",systemImage: "paperplane")
                        .font(.system(size:13))
                        .padding(.horizontal,16).frame(height:HeaderControlMetrics.height)
                        .foregroundStyle(.primary)
                        .contentShape(RoundedRectangle(cornerRadius: HeaderControlMetrics.cornerRadius, style: .continuous))
                }.buttonStyle(SurfaceButtonStyle(background:Color.white.opacity(0.08),cornerRadius:HeaderControlMetrics.cornerRadius)).disabled(true).opacity(0.5)
                    .help("Wireless file transfer is not implemented yet. Export a full-resolution print file with File → Export Print File.")
                }
                }
                workspaceTabs
            }.padding(.horizontal, 22).frame(height: 56)
                .background(WindowDragArea())
            Divider()
            if workspace.tab == .device {
                DeviceView(store:printers,printer:printers.link)
            } else if workspace.tab == .preview {
                PrintPreviewView(preview: preview,workspace: workspace)
            } else {
                ZStack {
                    // The scene and docked controls share a stable canvas layout.
                    // The inset content projection preserves camera framing and control positions.
                    MetalViewport(workspace: workspace,
                                  contentInsets: NSEdgeInsets(top: 41,left: 281,bottom: 0,right: objectsPanelExpanded ? 221 : 0))
                        .id(workspace.documentRevision)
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
                                if workspace.tool != .select,
                                   !workspace.selection.isEmpty, workspace.busyMessage == nil {
                                    QuickTransformPanel(workspace:workspace,tool:workspace.tool)
                                        .padding(16).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomLeading)
                                }
                                if workspace.tool != .select, !workspace.selection.isEmpty, workspace.busyMessage == nil {
                                    TransformKeyGuide(tool:workspace.tool,instant:workspace.instantTransformActive,
                                                      panelOpen:workspace.transformPanel != nil)
                                        .padding(20).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomTrailing)
                                        .allowsHitTesting(false)
                                }
                                if !workspace.xrayEnabled {
                                    StudioShadingControls(workspace:workspace)
                                        .padding(16).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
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
                preview.slicePlate(objects: workspace.visibleObjects, material: workspace.material,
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
                workspace.openFiles(urls)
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
                        .foregroundStyle(workspace.tab == tab || hoveredTab == tab ? Color.white : Color.secondary)
                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(SurfaceButtonStyle(cornerRadius:14,selected:workspace.tab == tab,hoverBackground:AppTheme.propertySeparator))
                .onHover { hoveredTab = $0 ? tab : nil }
                .accessibilityAddTraits(workspace.tab == tab ? .isSelected : [])
            }
        }
        .padding(6)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .animation(.easeInOut(duration: 0.15), value: workspace.tab)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Workspace")
    }

    private var toolStrip: some View {
        HStack(spacing: 12) {
            HStack(spacing:2) {
                ForEach(TransformTool.allCases) { tool in
                    Button { workspace.tool = tool } label: {
                        Image(systemName:tool.symbol).font(.system(size:13))
                            .frame(width:27,height:24)
                    }.buttonStyle(SurfaceButtonStyle(cornerRadius:6,selected:workspace.tool == tool))
                        .help("\(tool.rawValue) (\(shortcuts.title(tool.shortcutAction))) · \(shortcuts.title(.cycleTool)) cycles tools")
                        .accessibilityLabel(tool.rawValue)
                        .accessibilityAddTraits(workspace.tool == tool ? .isSelected : [])
                }
            }.padding(2).background(AppTheme.panelBackground,in:RoundedRectangle(cornerRadius:7))
            if !workspace.selection.isEmpty {
                Divider().frame(height:20)
                Button(action: workspace.center) { Image(systemName: "align.horizontal.center") }.help("Center selection on plate")
                Button(action: workspace.drop) { Image(systemName: "arrow.down.to.line") }.help("Drop each selected part to the plate")
            }
            Spacer(minLength: 0)
                Button(action: workspace.arrange) { Label("Arrange", systemImage: "square.grid.3x3") }
                    .help("Arrange parts with support clearance. Keep current orientations when they fit; try rotations if needed.")
                    .disabled(workspace.visibleObjects.isEmpty || workspace.busyMessage != nil)
            Button(action: workspace.autoPrepare) { Label("Auto-prepare",systemImage: "wand.and.stars") }
                .help("Compare inclined orientations and layer cross-sections, arrange with support clearance, and generate adaptive anchors and lighter local coverage. Undo restores the previous setup.")
                .disabled(workspace.visibleObjects.isEmpty || workspace.busyMessage != nil)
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
                        ObjectVisibilityEye(workspace:workspace,object:object)
                            .frame(width:22,height:24)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(object.name).lineLimit(1).foregroundStyle(object.isVisible ? .primary : .secondary)
                            Text("\(object.mesh.triangleCount.formatted()) triangles").font(.caption2).foregroundStyle(.secondary)
                        }
                        if object.isVisible && !BuildPlate.contains(object.worldBounds) { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).help("Outside build volume") }
                    }.padding(.vertical, 5).tag(object.id)
                }
            }.listStyle(.sidebar).scrollContentBackground(.hidden)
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
        }.buttonStyle(SurfaceButtonStyle()).foregroundStyle(.primary)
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
            ForEach(Array(workspace.visibleObjects.enumerated()), id: \.element.id) { index, object in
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
                        Label("Outside build volume",systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                    }
                    if let report = workspace.inspections[object.mesh.id] {
                        Label(report.hasEdgeIssues ? "Edge issues found" : "No edge issues found",
                              systemImage: report.hasEdgeIssues ? "exclamationmark.triangle" : "checkmark.circle")
                            .foregroundStyle(report.hasEdgeIssues ? Color.yellow : Color.green)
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
    @ObservedObject private var shortcuts = ShortcutSettings.shared
    var body: some View {
        VStack(alignment:.leading,spacing:7) {
            hint("X","X axis")
            hint("Y","Y axis")
            hint("Z","Z axis")
            if tool != .rotate { hint("⇧ XYZ","Plane constraint") }
            if let binding = shortcuts.binding(tool.shortcutAction) {
                hint(binding.display,instant ? (tool == .scale ? "Uniform scale" : "Screen space") : (panelOpen ? "Start transform" : "Press twice to transform"))
            }
            if instant {
                hint("0–9","Enter value")
                hint("↵","Confirm")
            }
            if instant { hint("Esc","Cancel") }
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
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text(tool.rawValue).font(.system(size:13,weight:.semibold))
                Spacer()
                if hasNonDefaultTransform {
                    Button { workspace.resetTransform(tool) } label: {
                        Image(systemName:"smallcircle.filled.circle").font(.system(size:11,weight:.medium))
                            .frame(width:22,height:22)
                    }.buttonStyle(SurfaceButtonStyle()).foregroundStyle(.secondary)
                        .disabled(workspace.instantTransformActive || workspace.busyMessage != nil)
                        .help(tool == .move ? "Center selection on the plate and drop to its surface" :
                              (tool == .rotate ? "Reset selected rotations to 0°" : "Restore selected objects to their imported size (100%)"))
                        .accessibilityLabel("Reset \(tool.rawValue)")
                }
            }.frame(height:22)
            if workspace.instantTransformActive {
                Text("\(tool == .move ? "Distance" : (tool == .rotate ? "Angle" : "Scale factor")) · \(workspace.transformConstraint)")
                    .font(.system(size:11)).foregroundStyle(.secondary)
                if let value = workspace.transformReadout {
                    switch value {
                    case .move(let delta):
                        HStack(spacing:8) {
                            ForEach(0..<3) { axis in
                                VStack(alignment:.leading,spacing:4) {
                                    readout(delta[axis],unit:"mm",axis:axis)
                                }
                            }
                        }
                    case .rotate(let radians): readout(radians*180 / .pi,unit:"°")
                    case .scale(let factor):
                        let factors = SIMD3<Float>(repeating:1)+workspace.transformMask*(factor-1)
                        HStack(spacing:8) {
                            ForEach(0..<3) { axis in
                                VStack(alignment:.leading,spacing:4) {
                                    readout(factors[axis],unit:"×",axis:axis)
                                }
                            }
                        }
                    }
                } else { Text("Enter a valid value").font(.system(size:12)).foregroundStyle(.secondary) }
            } else if let object = workspace.selected {
                Text(tool == .move ? "Position · mm" : (tool == .rotate ? "Rotation · degrees" : "Scale · percent"))
                    .font(.system(size:11)).foregroundStyle(.secondary)
                TransformBar(object:object,tool:tool,apply:workspace.apply,insetAxisMarkers:true).id(object.id)
            } else {
                Text("\(workspace.selection.count) parts selected").font(.system(size:12))

            }
        }.padding(14).frame(width:320,alignment:.leading)
            .background(AppTheme.panelBackground,in:RoundedRectangle(cornerRadius:12))
            .overlay { RoundedRectangle(cornerRadius:12).strokeBorder(AppTheme.propertySeparator,lineWidth:1).allowsHitTesting(false) }
    }
    private var hasNonDefaultTransform: Bool {
        workspace.selectedObjects.contains { object in
            let values = tool == .scale ? object.transform.worldAxisScale :
                (tool == .rotate ? object.transform.rotation : object.transform.position)
            let baseline: Float = tool == .scale ? 1 : 0
            // Ignore floating-point residue around the default values.
            return (0..<3).contains { abs(values[$0]-baseline) > 0.00001 }
        }
    }
    private func readout(_ number: Float,unit: String,axis: Int? = nil) -> some View {
        Text("\(number.formatted(.number.precision(.fractionLength(2)))) \(unit)")
            .font(.system(size:12,weight:.medium,design:.monospaced)).monospacedDigit()
            .frame(maxWidth:.infinity,alignment:.trailing).padding(.horizontal,8).padding(.vertical,7)
            .background(AppTheme.panelInputBackground,in:RoundedRectangle(cornerRadius:7))
            .modifier(AxisInputMarker(axis:axis))
    }

}

private struct AxisInputMarker: ViewModifier {
    let axis: Int?
    func body(content: Content) -> some View {
        content.overlay(alignment:.leading) {
            if let axis {
                RoundedRectangle(cornerRadius:1).fill([Color.red,.green,.blue][axis])
                    .frame(width:2,height:12).padding(.leading,2).allowsHitTesting(false)
            }
        }
    }
}
struct TransformBar: View {
    let object: SceneObject
    let tool: TransformTool
    let apply: (Transform) -> Void
    var insetAxisMarkers = false
    var body: some View {
        HStack(spacing: 8) {
            switch tool {
            case .select, .move: vector(\.position, unit: "mm")
            case .rotate: vector(\.rotation, unit: "°")
            case .scale:
                HStack(spacing:8) {
                    ForEach(0..<3) { axis in
                        HStack(spacing:6) {
                            if !insetAxisMarkers { axisLabel(axis) }
                            field(object.transform.worldAxisScale[axis]*100,axis:axis,unit:insetAxisMarkers ? "%" : nil) { value in
                                let current = object.transform.worldAxisScale[axis]
                                var factors = SIMD3<Float>(repeating:1)
                                factors[axis] = value/100/current
                                apply(object.transform.scaled(by:factors,about:object.worldBounds.center))
                            }
                        }
                    }
                    if !insetAxisMarkers { Text("%").font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
    }
    private func vector(_ path: WritableKeyPath<Transform, SIMD3<Float>>, unit: String) -> some View {
        HStack(spacing: 8) {
            ForEach(0..<3) { axis in
                HStack(spacing: 6) {
                    if !insetAxisMarkers { axisLabel(axis) }
                    field(object.transform[keyPath: path][axis],axis:axis,unit:insetAxisMarkers ? unit : nil) { value in
                        var next = object.transform; next[keyPath: path][axis] = value; apply(next)
                    }
                }
            }
            if !insetAxisMarkers { Text(unit).font(.caption).foregroundStyle(.secondary) }
        }
    }
    private func axisLabel(_ axis: Int) -> some View {
        Text(["X","Y","Z"][axis]).font(.system(size:10,weight:.bold))
            .foregroundStyle([Color.red,.green,.blue][axis])
            .fixedSize().frame(width:12).layoutPriority(1)
    }
    private func field(_ value: Float,axis: Int,unit: String?,commit: @escaping (Float) -> Void) -> some View {
        HStack(spacing:3) {
            CommitTransformField(value:value,commit:commit)
            if let unit { Text(unit).font(.system(size:10)).foregroundStyle(.secondary) }
        }.padding(.leading,insetAxisMarkers ? 10 : 6).padding(.trailing,6)
            .frame(width:insetAxisMarkers ? nil : 64,height:insetAxisMarkers ? 26 : 22)
            .frame(maxWidth:insetAxisMarkers ? .infinity : nil)
            .modifier(PanelInputSurface())
            .modifier(AxisInputMarker(axis:insetAxisMarkers ? axis : nil))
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
    func sizeThatFits(_ proposal: ProposedViewSize,nsView: NSTextField,context: Context) -> CGSize? {
        // Honor SwiftUI's allocated width so the native field cannot overdraw its axis label.
        let naturalHeight = ceil(nsView.cell?.cellSize.height ?? 16)
        return CGSize(width:proposal.width ?? 52,height:min(proposal.height ?? naturalHeight,naturalHeight))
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

/// Persistent printer context: quick selector; full configuration lives in Settings → Printers.
struct HeaderCameraControl: View {
    @ObservedObject var printer: PrinterLink
    var body: some View {
        Button { printer.setCameraEnabled(!printer.cameraRequested) } label: {
            Label(printer.cameraRequested ? "Turn camera off" : "Turn camera on",
                  systemImage:printer.cameraRequested ? "video.slash" : "video")
                .font(.system(size:13))
                .padding(.horizontal,16).frame(height:HeaderControlMetrics.height)
                .foregroundStyle(.primary)
                .contentShape(RoundedRectangle(cornerRadius:HeaderControlMetrics.cornerRadius,style:.continuous))
        }.buttonStyle(SurfaceButtonStyle(background:Color.white.opacity(0.08),cornerRadius:HeaderControlMetrics.cornerRadius))
            .disabled(printer.phase != .online && !printer.cameraRequested)
            .opacity(printer.phase == .online || printer.cameraRequested ? 1 : 0.5)
            .help(printer.phase == .online ? "Toggle the printer camera" : "Connect the printer to view its camera")
    }
}

struct HeaderPrinterControl: View {
    @ObservedObject var store: PrinterStore
    @ObservedObject var printer: PrinterLink
    @Environment(\.openSettings) private var openSettings
    var body: some View {
        NativePrinterSelector(store:store,printer:printer,manage:{ openSettings() })
            .frame(width:PrinterSelectorCell.controlWidth(for:store.selected?.name ?? "Add printer"),height:HeaderControlMetrics.height)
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
                NeutralDropdown(selection: Binding(get: { workspace.supportSettings.preset?.rawValue ?? (workspace.supportSettings.algorithm == .adaptiveV1 ? "Adaptive (Custom)":"Custom") },
                                                   set: { name in if let preset = SLASupports.Settings.Preset(rawValue: name) {
                                                       var settings = SLASupports.Settings(preset: preset)
                                                       settings.padBevel = workspace.supportSettings.padBevel
                                                       workspace.supportSettings = settings
                                                   } }),
                                options: SLASupports.Settings.Preset.allCases.map { DropdownOption($0.rawValue) }
                                    + (workspace.supportSettings.preset == nil ? [DropdownOption(workspace.supportSettings.algorithm == .adaptiveV1 ? "Adaptive (Custom)":"Custom")] : []),
                                label: "Support preset",fontSize:11).frame(width: 104)
            }
            groupDivider
            VStack(spacing: 8) {
                field("Tip diameter", \.tipRadius, unit: "mm", scale: 2)
                    .help(workspace.supportSettings.algorithm == .adaptiveV1 ? "Baseline contact diameter. Adaptive supports strengthen anchors and reinforcement and use smaller tips for ordinary coverage.":"Diameter where each support touches the model.")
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
                    .foregroundStyle(workspace.supportCoverageNeedsReview ? Color.yellow : (workspace.supportSettings.isValid ? Color.secondary : Color.orange))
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
        if printer.isOffline { return .secondary }
        return switch printer.phase {
        case .off: .secondary
        case .connecting: .yellow
        case .failed: .orange
        case .online: printer.workState == nil || ["free","idle"].contains(printer.workState ?? "") ? AppTheme.accent : .yellow
        }
    }
    private var title: String {
        if printer.isOffline { return "Offline" }
        return switch printer.phase {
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


/// Visibility eyes don't use NSButton's focus, selection or highlight appearance.
private struct ObjectVisibilityEye: NSViewRepresentable {
    @ObservedObject var workspace: Workspace
    let object: SceneObject
    func makeNSView(context: Context) -> VisibilityEyeControl { VisibilityEyeControl(frame:.zero) }
    func updateNSView(_ control: VisibilityEyeControl,context: Context) {
        control.workspace = workspace; control.objectID = object.id; control.objectVisible = object.isVisible
        control.isEnabled = workspace.busyMessage == nil && !workspace.instantTransformActive
        control.setAccessibilityLabel("\(object.isVisible ? "Hide" : "Show") \(object.name)")
        control.needsDisplay = true
    }
}
private final class VisibilityEyeControl: NSControl {
    private final class WeakEye { weak var value: VisibilityEyeControl?; init(_ value: VisibilityEyeControl) { self.value = value } }
    private static var eyes: [WeakEye] = []
    static var registered: [VisibilityEyeControl] { eyes.compactMap(\.value) }
    weak var workspace: Workspace?
    var objectID: UUID?
    var objectVisible = true
    override var acceptsFirstResponder: Bool { false }
    override init(frame:NSRect) {
        super.init(frame:frame)
        focusRingType = .none
        setAccessibilityElement(true); setAccessibilityRole(.button)
        Self.eyes.removeAll { $0.value == nil }; Self.eyes.append(WeakEye(self))
    }
    required init?(coder:NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func draw(_ dirtyRect:NSRect) {
        let tint = NSColor.white.withAlphaComponent(isEnabled ? (objectVisible ? 0.85 : 0.5) : 0.3)
        let configuration = NSImage.SymbolConfiguration(pointSize:13,weight:.regular)
            .applying(NSImage.SymbolConfiguration(paletteColors:[tint]))
        let image = NSImage(systemSymbolName:objectVisible ? "eye" : "eye.slash",accessibilityDescription:nil)?
            .withSymbolConfiguration(configuration)
        if let image {
            let size = image.size
            image.draw(in:NSRect(x:bounds.midX-size.width/2,y:bounds.midY-size.height/2,width:size.width,height:size.height))
        }
    }
    override func accessibilityPerformPress() -> Bool {
        guard isEnabled,let workspace,let objectID,workspace.beginVisibilityPaint(objectID) else { return false }
        workspace.endVisibilityPaint(); return true
    }
    override func mouseDown(with event:NSEvent) {
        guard isEnabled,let workspace,let objectID,let window else { return }
        // Commit an existing field editor without focusing the eye or selecting its row.
        window.makeFirstResponder(nil)
        VisibilityEyeDrag.begin(workspace:workspace,id:objectID,window:window,point:event.locationInWindow)
    }
}

/// Capture one app-local stroke independently of the initiating row's lifetime.
@MainActor
private final class VisibilityEyeDrag {
    private static var active: VisibilityEyeDrag?
    private let workspace: Workspace
    private weak var window: NSWindow?
    private var lastPoint: NSPoint
    private var monitor: Any?
    private var observers: [NSObjectProtocol] = []
    private var finished = false
    private init(workspace: Workspace,window: NSWindow,point:NSPoint) {
        self.workspace = workspace; self.window = window; lastPoint = point
    }
    static func begin(workspace:Workspace,id:UUID,window:NSWindow,point:NSPoint) {
        active?.finish()
        guard workspace.beginVisibilityPaint(id) else { return }
        let session = VisibilityEyeDrag(workspace:workspace,window:window,point:point)
        active = session
        session.monitor = NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDragged,.leftMouseUp]) { [weak session] event in
            let handled = MainActor.assumeIsolated {
                guard let session,!session.finished else { return false }
                if event.window === session.window { session.paint(to:event.locationInWindow,event:event) }
                if event.type == .leftMouseUp { session.finish() }
                return true
            }
            return handled ? nil : event
        }
        for (name,object) in [(NSApplication.willResignActiveNotification,nil as AnyObject?),
                              (NSWindow.didResignKeyNotification,window),(NSWindow.willCloseNotification,window)] {
            session.observers.append(NotificationCenter.default.addObserver(forName:name,object:object,queue:.main) { [weak session] _ in
                MainActor.assumeIsolated { session?.finish() }
            })
        }
    }
    private func paint(to point:NSPoint,event:NSEvent) {
        let eyes = VisibilityEyeControl.registered.filter {
            $0.workspace === workspace && $0.window === window && $0.isEnabled && !$0.isHiddenOrHasHiddenAncestor
        }
        _ = eyes.first?.autoscroll(with:event)
        for eye in eyes {
            let rect = eye.convert(eye.visibleRect,to:nil)
            guard !rect.isEmpty,let id = eye.objectID else { continue }
            if VisibilityStroke.crosses(from:SIMD2(Double(lastPoint.x),Double(lastPoint.y)),
                to:SIMD2(Double(point.x),Double(point.y)),minimum:SIMD2(Double(rect.minX),Double(rect.minY)),
                maximum:SIMD2(Double(rect.maxX),Double(rect.maxY))) { workspace.paintVisibility(id) }
        }
        lastPoint = point
    }
    private func finish() {
        guard !finished else { return }; finished = true
        if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil
        for observer in observers { NotificationCenter.default.removeObserver(observer) }; observers.removeAll()
        workspace.endVisibilityPaint()
        if Self.active === self { Self.active = nil }
    }
}

/// Temporary shader controls for choosing the final default material appearance.
struct StudioShadingControls: View {
    @ObservedObject var workspace:Workspace
    @State private var expanded=true
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text("Material tuning").font(.system(size:12,weight:.semibold))
                Spacer()
                Button { expanded.toggle() } label: { Image(systemName:expanded ? "chevron.up":"chevron.down") }.buttonStyle(.plain)
            }
            if expanded {
                parameter("Cavity darkness",\.cavityDarkness,range:0...1)
                parameter("Edge highlight",\.edgeHighlight,range:0...1)
                parameter("Cavity radius",\.cavityRadius,range:0...3)
                Divider()
                parameter("Contact line",\.contactLine,range:0...1)
                parameter("Line width · pt",\.lineWidth,range:0...3)
                parameter("Specular",\.specular,range:0...2)
                parameter("Highlight width",\.highlightWidth,range:0.5...3,inputRange:0.5...3)
                parameter("Fill light",\.fillLight,range:0...2,inputRange:0...2)
                Text("Edge highlight creates the bright bevel effect. Contact line controls the dark overlap rim separately.")
                    .font(.system(size:10)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                HStack {
                    Button("Edges only") {
                        workspace.studioShading.cavityDarkness=0
                        workspace.studioShading.edgeHighlight=0
                    }
                    Button("Defaults") { workspace.studioShading=StudioShadingSettings() }
                    Spacer(minLength:0)
                    Button("Copy") {
                        let s=workspace.studioShading
                        let text="Cavity darkness: \(s.cavityDarkness)\nEdge highlight: \(s.edgeHighlight)\nCavity radius: \(s.cavityRadius)\nContact line: \(s.contactLine)\nLine width (pt): \(s.lineWidth)\nSpecular: \(s.specular)\nHighlight width: \(s.highlightWidth)\nFill light: \(s.fillLight)"
                        NSPasteboard.general.clearContents();NSPasteboard.general.setString(text,forType:.string)
                    }
                }.font(.system(size:10)).buttonStyle(.bordered).tint(.gray)
            }
        }.padding(12).frame(width:280)
            .background(Color(white:0.065),in:RoundedRectangle(cornerRadius:12))
    }
    private func parameter(_ label:String,_ key:WritableKeyPath<StudioShadingSettings,Double>,range:ClosedRange<Double>,inputRange:ClosedRange<Double> = 0...100) -> some View {
        HStack(spacing:8) {
            Text(label).font(.system(size:11)).frame(width:108,alignment:.leading)
            Slider(value:Binding(get:{workspace.studioShading[keyPath:key]},set:{workspace.studioShading[keyPath:key]=$0}),in:range)
                .controlSize(.mini).accessibilityLabel(label)
            StudioShadingNumber(value:Binding(get:{workspace.studioShading[keyPath:key]},set:{workspace.studioShading[keyPath:key]=$0}),label:label,range:inputRange)
        }
    }
}
private struct StudioShadingNumber: View {
    @Binding var value:Double
    let label:String
    let range:ClosedRange<Double>
    @State private var text=""
    @FocusState private var focused:Bool
    private func sync() { text=value.formatted(.number.precision(.fractionLength(0...3))) }
    var body:some View {
        TextField("",text:$text).font(.system(size:11).monospacedDigit()).textFieldStyle(.plain)
            .multilineTextAlignment(.trailing).foregroundStyle(.white).focused($focused)
            .padding(.horizontal,6).frame(width:48,height:24)
            .modifier(PanelInputSurface(focused:focused)).accessibilityLabel(label)
            .onAppear { sync() }
            .onChange(of:text) { _,new in
                if let number=Double(new),number.isFinite,range.contains(number),value != number { value=number }
            }
            .onChange(of:value) { _,_ in if !focused { sync() } }
            .onChange(of:focused) { _,active in if !active { sync() } }
            .onSubmit { focused=false;sync() }
    }
}
