import SwiftUI
import ResinroomCore
import UniformTypeIdentifiers

struct WorkspaceView: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var printers: PrinterStore
    @ObservedObject var preview: PrintPreview
    @State private var importUnit: ImportUnit = .millimeters
    @AppStorage("partsPanelWidth") private var partsPanelWidth = 230.0
    @AppStorage("propertiesPanelVisible") private var partsPanelVisible = true
    private var clampedPartsWidth: Double { min(360, max(180, partsPanelWidth)) }
    @State private var hoveredTab: WorkspaceTab?
    @ObservedObject private var shortcuts = ShortcutSettings.shared
    private let accent = AppTheme.accent

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: 14) {
                HStack(spacing: 8) {
                    HeaderPrinterControl(store: printers,printer: printers.link)
                    Text("/").font(.system(size:13)).foregroundStyle(.tertiary)
                    HeaderMaterialControl(workspace: workspace)
                }.padding(.leading,60)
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
                    .buttonStyle(SurfaceButtonStyle(background:AppTheme.subtleSurface,cornerRadius:HeaderControlMetrics.cornerRadius))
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
                }.buttonStyle(SurfaceButtonStyle(background:AppTheme.subtleSurface,cornerRadius:HeaderControlMetrics.cornerRadius)).disabled(true).opacity(0.5)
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
                                  contentInsets: NSEdgeInsets(top: 0, left: partsPanelVisible ? clampedPartsWidth + SidebarResizeDrag.handleWidth : SidebarResizeDrag.railWidth, bottom: 0, right: 0))
                        .id(workspace.documentRevision)
                    HStack(spacing: 0) {
                        DockedSidebar(width: $partsPanelWidth, visible: $partsPanelVisible, range: 180...360, trailing: false, title: "parts") {
                            inspector.frame(width: clampedPartsWidth).background(AppTheme.background)
                        }
                        VStack(spacing: 0) {
                            ZStack {
                                Color.clear.allowsHitTesting(false)
                                ViewportToolDock(workspace:workspace)
                                    .padding(12).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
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
                                if workspace.tool == .supports, workspace.busyMessage == nil {
                                    SupportToolPanel(workspace:workspace)
                                        .padding(16).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomLeading)
                                }
                                if workspace.tool == .holes, workspace.busyMessage == nil {
                                    HoleToolPanel(workspace:workspace)
                                        .padding(16).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomLeading)
                                }
                                if !workspace.tool.editsPart, workspace.stepPanelVisible, workspace.busyMessage == nil {
                                    StepSettingsPanel(workspace:workspace)
                                        .padding(16).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomLeading)
                                }
                                if workspace.tool.isTransform, !workspace.stepPanelVisible,
                                   !workspace.selection.isEmpty, workspace.busyMessage == nil {
                                    QuickTransformPanel(workspace:workspace,tool:workspace.tool)
                                        .padding(16).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomLeading)
                                }
                                if workspace.tool.isTransform, !workspace.selection.isEmpty, workspace.busyMessage == nil {
                                    TransformKeyGuide(tool:workspace.tool,instant:workspace.instantTransformActive,
                                                      panelOpen:workspace.transformPanel != nil)
                                        .padding(20).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomTrailing)
                                        .allowsHitTesting(false)
                                }
                                if let summary = workspace.preparationSummary,
                                   summary.revision == workspace.plateRevision, workspace.busyMessage == nil {
                                    preparationResult(summary)
                                        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                }
                                if let notice = workspace.operationNotice {
                                    Text(notice.text).font(.system(size: 12))
                                        .padding(10).background(AppTheme.panelBackground, in: RoundedRectangle(cornerRadius: 8))
                                        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                                        .onDisappear {
                                            if workspace.operationNotice?.id == notice.id { workspace.operationNotice = nil }
                                        }
                                        .task(id: notice.id) {
                                            try? await Task.sleep(for: .seconds(2.5))
                                            if !Task.isCancelled, workspace.operationNotice?.id == notice.id { workspace.operationNotice = nil }
                                        }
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
                    }
                }
            }
        }

        .task(id: workspace.tab == .preview ? workspace.plateRevision.uuidString : "") {
            if workspace.tab == .preview && !workspace.showExternalPrint {
                preview.slicePlate(objects: workspace.visibleObjects, material: workspace.material,
                                   settings: nil,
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
                        .foregroundStyle(workspace.tab == tab ? Color.white : (hoveredTab == tab ? Color.primary : Color.secondary))
                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(SurfaceButtonStyle(cornerRadius:14,selected:workspace.tab == tab,hoverBackground:AppTheme.propertySeparator))
                .onHover { hoveredTab = $0 ? tab : nil }
                .accessibilityAddTraits(workspace.tab == tab ? .isSelected : [])
            }
        }
        .padding(6)
        .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .animation(.easeInOut(duration: 0.15), value: workspace.tab)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Workspace")
    }

    private func preparationResult(_ summary: Workspace.PreparationSummary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Auto-prepare complete", systemImage: summary.reviewCount > 0 ? "exclamationmark.triangle" : "checkmark.circle")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(summary.reviewCount > 0 ? AppTheme.warning : Color.green)
                Spacer()
                Button(action: workspace.dismissPreparationSummary) { Image(systemName: "xmark") }
                    .buttonStyle(.plain).accessibilityLabel("Dismiss preparation result")
            }
            Text("\(summary.reorientedParts) parts reoriented · \(summary.supportCount) supports")
                .font(.system(size: 12))
            Text(summary.reviewCount > 0 ? "\(summary.reviewCount) checks need review" : "Review layer checks in Preview")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            HStack {
                Button("Review issues") {
                    partsPanelVisible = true
                    workspace.tab = .preview
                }
                Button("Undo", action: workspace.undoPreparation).disabled(!workspace.canUndo)
            }
        }
        .padding(12).frame(width: 300)
        .background(AppTheme.panelBackground, in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(AppTheme.propertySeparator) }
    }

    private var inspector: some View { PartTree(workspace: workspace) }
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
                .frame(width:42,height:20).background(Color.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:5))
            Text(title)
        }
    }
}

/// Cancel and OK for the tools that edit a part by clicking it, on Esc and Return.
private struct EditToolConfirmation: View {
    @ObservedObject var workspace: Workspace
    var body: some View {
        HStack(spacing:6) {
            Button(action:workspace.cancelSupportEdits) {
                Text("Cancel").font(.system(size:12)).frame(maxWidth:.infinity,minHeight:26).contentShape(Rectangle())
            }.buttonStyle(SurfaceButtonStyle(background:AppTheme.controlBackground))
                .keyboardShortcut(.cancelAction).help("Undo the changes made since opening this tool (Esc)")
            Button(action:workspace.confirmSupportEdits) {
                Text("OK").font(.system(size:12,weight:.medium)).frame(maxWidth:.infinity,minHeight:26).contentShape(Rectangle())
            }.buttonStyle(SurfaceButtonStyle(selected:true))
                .keyboardShortcut(.defaultAction).help("Keep these changes (Return)")
        }
    }
}

/// Click to place a hole. Holes are cut when the part is sliced, so the mesh itself never changes.
private struct HoleToolPanel: View {
    @ObservedObject var workspace: Workspace
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            if let part = workspace.supportEditTarget {
                Text("Edit holes · \(part.name)").font(.system(size:12,weight:.semibold)).lineLimit(1).truncationMode(.middle)
                HStack(spacing:8) {
                    Text("Size").font(.system(size:11)).foregroundStyle(.secondary)
                    Slider(value:$workspace.holeDiameter,in:1...10,step:0.5).controlSize(.small).labelsHidden()
                    Text("\(workspace.holeDiameter.formatted(.number.precision(.fractionLength(1)))) mm")
                        .font(.system(size:11,design:.monospaced)).monospacedDigit().frame(width:52,alignment:.trailing)
                }
                Text("Click to add a hole. Click a hole to remove it.").font(.system(size:11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal:false,vertical:true)
            } else {
                Text("Edit holes").font(.system(size:12,weight:.semibold))
                Text(workspace.selection.isEmpty ? "Click a part to edit its holes." : "Select just one part to edit its holes.")
                    .font(.system(size:11)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            EditToolConfirmation(workspace:workspace)
        }.padding(14).frame(width:280,alignment:.leading)
            .background(AppTheme.panelBackground,in:RoundedRectangle(cornerRadius:12))
            .overlay { RoundedRectangle(cornerRadius:12).strokeBorder(AppTheme.propertySeparator,lineWidth:1).allowsHitTesting(false) }
    }
}

/// The viewport's tools, floating over its left edge in small groups.
private struct ViewportToolDock: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject private var shortcuts = ShortcutSettings.shared
    private func dockButton(_ symbol: String, _ help: String, selected: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action:action) {
            Image(systemName:symbol).font(.system(size:15)).frame(width:36,height:34).contentShape(Rectangle())
        }.buttonStyle(SurfaceButtonStyle(cornerRadius:7,selected:selected))
            .help(help).accessibilityLabel(help)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
    private func group<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing:1) { content() }.padding(2)
            .background(AppTheme.panelBackground,in:RoundedRectangle(cornerRadius:9,style:.continuous))
    }
    var body: some View {
        HStack(spacing:10) {
            group {
                ForEach(TransformTool.allCases) { tool in
                    dockButton(tool.symbol,"\(tool.rawValue) (\(shortcuts.title(tool.shortcutAction))) · \(shortcuts.title(.cycleTool)) cycles tools",selected:workspace.tool == tool) {
                        workspace.tool = tool
                    }
                }
            }
            group {
                dockButton("align.horizontal.center","Center selection on plate",action:workspace.center).disabled(workspace.selection.isEmpty)
                dockButton("arrow.down.to.line","Drop each selected part to the plate",action:workspace.drop).disabled(workspace.selection.isEmpty)
            }
            group {
                dockButton("square.grid.3x3","Arrange all visible parts with support clearance",action:workspace.arrange)
            }.disabled(workspace.visibleObjects.isEmpty)
            if workspace.tool == .supports || workspace.selectedStep == .supports { supportTools }
        }.disabled(workspace.busyMessage != nil)
    }
    /// Shown while Supports is selected. Picking one starts editing, with OK and Cancel in the panel beside it.
    private var supportTools: some View {
        group {
            ForEach(SupportAction.allCases) { action in
                Button {
                    workspace.supportAction = action
                    workspace.tool = .supports
                } label: {
                    SupportActionIcon(action:action).frame(width:36,height:34).contentShape(Rectangle())
                }.buttonStyle(SurfaceButtonStyle(cornerRadius:7,selected:workspace.tool == .supports && workspace.supportAction == action))
                    .help(action.rawValue).accessibilityLabel(action.rawValue)
            }
            if workspace.tool == .supports, workspace.supportAction.paint != nil { brushSize }
        }.disabled(workspace.supportEditTarget?.supports?.enabled != true)
    }
    private var brushSize: some View {
        HStack(spacing:6) {
            Slider(value:$workspace.supportBrushRadius,in:0.5...15).controlSize(.small).labelsHidden().frame(width:100)
                .help("Brush size").accessibilityLabel("Brush size")
            Text("\(workspace.supportBrushRadius.formatted(.number.precision(.fractionLength(1)))) mm")
                .font(.system(size:10,design:.monospaced)).monospacedDigit().foregroundStyle(.secondary).frame(width:42,alignment:.trailing)
        }.padding(.horizontal,8)
    }
}

/// Every part on the plate and the steps applied to it, like layers and their effects.
private struct PartTree: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject private var shortcuts = ShortcutSettings.shared
    @State private var renaming: UUID?
    @State private var draft = ""
    @FocusState private var nameFocused: Bool
    var body: some View {
        VStack(spacing:0) {
            ScrollView {
                VStack(spacing:2) {
                    if workspace.objects.isEmpty {
                        Text("Imported parts appear here.").font(.system(size:11)).foregroundStyle(.secondary).padding(.top,20)
                    }
                    ForEach(workspace.objects) { object in
                        partRow(object)
                        stepRows(object)
                    }
                }.padding(6)
            }
            Button(action:workspace.autoPrepare) {
                Label("Auto-prepare",systemImage:"wand.and.stars").font(.system(size:12)).frame(maxWidth:.infinity,minHeight:28).contentShape(Rectangle())
            }.buttonStyle(SurfaceButtonStyle(background:AppTheme.controlBackground))
                .help("Auto-prepare all visible parts: choose orientations, arrange and add supports. Undo restores the previous plate.")
                .disabled(workspace.visibleObjects.isEmpty)
                .padding(.horizontal,8).padding(.bottom,8)
            Divider()
            bar
        }.disabled(workspace.busyMessage != nil)
    }
    private var bar: some View {
        HStack(spacing:10) {
            Button(action:workspace.chooseImport) { Image(systemName:"square.and.arrow.down") }
                .help("Import a model (\(shortcuts.title(.importModel)))").accessibilityLabel("Import model")
            Button(action:workspace.duplicate) { Image(systemName:"plus.square.on.square") }
                .help("Duplicate selected parts").accessibilityLabel("Duplicate").disabled(workspace.selection.isEmpty)
            Menu {
                if workspace.supportEditTarget?.adjustments.hollow == nil { Button("Hollow",action:workspace.addHollow) }
                if workspace.supportEditTarget?.adjustments.holes == nil { Button("Holes",action:workspace.addHoles) }
            } label: { Image(systemName:"plus") }
                .menuIndicator(.hidden).fixedSize()
                .help("Add a step to the selected part: hollow it, or cut holes").accessibilityLabel("Add step")
                .disabled(workspace.supportEditTarget == nil || (workspace.supportEditTarget?.adjustments.hollow != nil && workspace.supportEditTarget?.adjustments.holes != nil))
            Spacer()
            Button(action:workspace.deleteFromPanel) { Image(systemName:"trash") }
                .help(workspace.selectedStep == nil ? "Delete selected parts" : "Delete the selected step. Supports can't be deleted, only hidden.")
                .accessibilityLabel("Delete").disabled(!workspace.canDeleteFromPanel)
        }.padding(12)
    }
    private func beginRename(_ object: SceneObject) { draft = object.name; renaming = object.id }
    private func finishRename(_ id: UUID) {
        guard renaming == id else { return }
        renaming = nil
        workspace.rename(id,to: draft)
    }
    private func partRow(_ object: SceneObject) -> some View {
        let selected = workspace.selection.contains(object.id) && workspace.selectedStep == nil
        return HStack(spacing:6) {
            ObjectVisibilityEye(workspace:workspace,object:object).frame(width:22,height:24)
            Image(systemName:"cube").font(.system(size:15)).foregroundStyle(object.isVisible ? .primary : .secondary)
            if renaming == object.id {
                TextField("Name",text:$draft).textFieldStyle(.plain).font(.system(size:13,weight:.medium))
                    .focused($nameFocused)
                    .onAppear { nameFocused = true }
                    .onSubmit { finishRename(object.id) }
                    .onExitCommand { renaming = nil }
                    .onChange(of:nameFocused) { _,focused in if !focused { finishRename(object.id) } }
            } else {
                Text(object.name).font(.system(size:13,weight:.medium)).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(object.isVisible ? .primary : .secondary)
            }
            Spacer(minLength:0)
            if object.isVisible && !BuildPlate.contains(object.worldBounds) {
                Image(systemName:"exclamationmark.triangle.fill").font(.system(size:10)).foregroundStyle(.orange).help("Outside the build volume")
            }
        }.padding(.horizontal,4).frame(minHeight:40)
            .background(selected ? AppTheme.controlBackground : (workspace.selection.contains(object.id) ? AppTheme.subtleSurface : Color.clear),in:RoundedRectangle(cornerRadius:6))
            .contentShape(Rectangle())
            .onTapGesture {
                let flags = NSEvent.modifierFlags
                workspace.selectPart(object.id,extend: flags.contains(.command) || flags.contains(.shift))
                if NSApp.currentEvent?.clickCount == 2 { beginRename(object) }
            }
            .contextMenu { partMenu(object) }
    }
    /// Actions apply to the clicked row, which may not be what's selected.
    private func selecting(_ object: SceneObject, then action: () -> Void) {
        if !workspace.selection.contains(object.id) { workspace.selection = [object.id] }
        workspace.selectedStep = nil
        action()
    }
    @ViewBuilder private func partMenu(_ object: SceneObject) -> some View {
        Button("Rename") { beginRename(object) }
        Button("Duplicate") { selecting(object) { workspace.duplicate() } }
        Button(object.isVisible ? "Hide" : "Show") { workspace.setVisible(!object.isVisible,object.id) }
        Divider()
        Button("Center on Plate") { selecting(object) { workspace.center() } }
        Button("Drop to Plate") { selecting(object) { workspace.drop() } }
        Divider()
        Button("Add Hollow") { workspace.selection = [object.id]; workspace.addHollow() }.disabled(object.adjustments.hollow != nil || !object.isVisible)
        Button("Add Holes") { workspace.selection = [object.id]; workspace.addHoles() }.disabled(object.adjustments.holes != nil || !object.isVisible)
        Divider()
        Button("Delete") { selecting(object) { workspace.deleteSelection() } }
    }
    @ViewBuilder private func stepRows(_ object: SceneObject) -> some View {
        stepRow(object,.supports,"Supports","",enabled: object.supports?.enabled ?? false,trailing: AnyView(levelMenu(object))) {
            workspace.setSupportsEnabled($0,on:object.id)
        }
        if let hollow = object.adjustments.hollow {
            stepRow(object,.hollow,"Hollow","\(hollow.wall.formatted(.number.precision(.fractionLength(1)))) mm",enabled:hollow.enabled) { on in
                workspace.editAdjustments(of:object.id) { $0.hollow?.enabled = on }
            }
        }
        if let holes = object.adjustments.holes {
            stepRow(object,.holes,"Holes","\(holes.items.count)",enabled:holes.enabled) { on in
                workspace.editAdjustments(of:object.id) { $0.holes?.enabled = on }
            }
        }
    }
    private func levelMenu(_ object: SceneObject) -> some View {
        Menu {
            ForEach(SLASupports.Settings.Preset.allCases) { preset in
                Button { workspace.setSupportLevel(preset,on:object.id) } label: {
                    if object.supports?.settings.preset == preset { Label(preset.rawValue,systemImage:"checkmark") } else { Text(preset.rawValue) }
                }
            }
            Divider()
            Button("More Settings…") { workspace.openSupportSettings(of:object.id) }
        } label: {
            HStack(spacing:3) {
                Text(object.supports?.settings.displayName ?? "").font(.system(size:10))
                Image(systemName:"chevron.down").font(.system(size:7,weight:.semibold))
            }.padding(.horizontal,6).padding(.vertical,2)
                .background(AppTheme.controlBackground,in:RoundedRectangle(cornerRadius:5)).contentShape(Rectangle())
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help("Support level for this part").accessibilityLabel("Support level for \(object.name)")
    }
    private func stepRow(_ object: SceneObject, _ step: Workspace.PartStep, _ title: String, _ value: String, enabled: Bool, trailing: AnyView? = nil, set: @escaping (Bool) -> Void) -> some View {
        let selected = workspace.selection.contains(object.id) && workspace.selectedStep == step
        return HStack(spacing:4) {
            Image(systemName:enabled ? "eye":"eye.slash").font(.system(size:11)).foregroundStyle(.secondary)
                .frame(width:22,height:22).contentShape(Rectangle())
                .onTapGesture { set(!enabled) }
                .help(enabled ? "Hide \(title) on this part" : "Show \(title) on this part")
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("\(enabled ? "Hide" : "Show") \(title) on \(object.name)")
            Text(title).font(.system(size:11)).foregroundStyle(enabled ? .primary : .secondary)
            Spacer(minLength:4)
            if let trailing { trailing } else { Text(value).font(.system(size:10)).foregroundStyle(.secondary).lineLimit(1) }
        }.padding(.leading,26).padding(.trailing,8).frame(minHeight:24)
            .background(selected ? AppTheme.accent.opacity(0.28) : Color.clear,in:RoundedRectangle(cornerRadius:6))
            .contentShape(Rectangle())
            .onTapGesture { workspace.selectStep(step,of:object.id) }
            .contextMenu {
                Button(enabled ? "Hide" : "Show") { set(!enabled) }
                if step == .holes {
                    Button("Edit Holes") { workspace.selectStep(step,of:object.id); workspace.tool = .holes }.disabled(!enabled || !object.isVisible)
                }
                if step == .supports { Button("More Settings…") { workspace.openSupportSettings(of:object.id) } }
                if step != .supports {
                    Divider()
                    Button("Delete") { workspace.selectStep(step,of:object.id); workspace.deleteSelectedStep() }
                }
            }
    }
}

/// The selected step's settings, floating over the model. Showing and hiding a step belongs to its row in the list.
private struct StepSettingsPanel: View {
    @ObservedObject var workspace: Workspace
    private var part: SceneObject? { workspace.supportEditTarget }
    @ViewBuilder private var card: some View {
        switch workspace.selectedStep {
        case .supports?: SupportSettingsView(workspace:workspace)
        case .hollow?: if let part, let hollow = part.adjustments.hollow { hollowCard(part,hollow) }
        case .holes?: if let part, let holes = part.adjustments.holes { holesCard(part,holes) }
        case nil: EmptyView()
        }
    }
    var body: some View {
        ViewThatFits(in:.vertical) {
            framed(card)
            ScrollView { framed(card) }.frame(width:280)
        }
    }
    private func framed<Content: View>(_ content: Content) -> some View {
        content.frame(width:280)
            .overlay { RoundedRectangle(cornerRadius:12,style:.continuous).strokeBorder(AppTheme.propertySeparator,lineWidth:1).allowsHitTesting(false) }
    }
    private func hollowCard(_ part: SceneObject, _ hollow: PartAdjustments.Hollow) -> some View {
        PrintSettingsCard {
            Text("Hollow")
        } content: {
            VStack(alignment:.leading,spacing:8) {
                HStack(spacing:8) {
                    Text("Wall").font(.system(size:11))
                    Slider(value:Binding(get: { hollow.wall },set: { value in workspace.editAdjustments(of:part.id) { $0.hollow?.wall = value } }),
                           in:1...6,step:0.5).controlSize(.small).labelsHidden()
                    Text("\(hollow.wall.formatted(.number.precision(.fractionLength(1)))) mm")
                        .font(.system(size:11,design:.monospaced)).monospacedDigit().frame(width:52,alignment:.trailing)
                }.disabled(!hollow.enabled)
                if part.hollowIsPending || workspace.hollowCalculating && hollow.enabled {
                    Text("Calculating…").font(.system(size:11)).foregroundStyle(.secondary)
                } else if hollow.enabled, part.resolvedShell?.mesh == nil {
                    Text("Too thin to hollow at this wall.").font(.system(size:11)).foregroundStyle(AppTheme.warning)
                }
            }
        }
    }
    private func holesCard(_ part: SceneObject, _ holes: PartAdjustments.Holes) -> some View {
        PrintSettingsCard {
            Text(holes.items.isEmpty ? "Holes" : "Holes · \(holes.items.count)")
        } content: {
            Button { workspace.tool = .holes } label: {
                Text("Edit Holes").font(.system(size:12)).frame(maxWidth:.infinity,minHeight:26).contentShape(Rectangle())
            }.buttonStyle(SurfaceButtonStyle(background:AppTheme.controlBackground)).disabled(!holes.enabled)
        }
    }
}

/// Resin applies to the whole plate, so it sits beside the printer rather than with a part's settings.
struct HeaderMaterialControl: View {
    @ObservedObject var workspace: Workspace
    @State private var showingDetails = false
    var body: some View {
        Menu {
            if workspace.isLoadingMaterials { Text("Loading materials…") }
            // A material saved with a project can be missing from this computer's library.
            if let saved = workspace.material, !workspace.materials.contains(where: { $0.id == saved.id }) {
                Button { } label: { Label(saved.label + " (saved)",systemImage: "checkmark") }
            }
            ForEach(workspace.materials,id: \.id) { profile in
                Button { workspace.selectMaterial(profile.id) } label: {
                    if profile.id == workspace.material?.id { Label(profile.label,systemImage: "checkmark") } else { Text(profile.label) }
                }
            }
            if workspace.material != nil {
                Divider()
                Button("Material Details…") { showingDetails = true }
            }
        } label: {
            // Plain text, so it reads as part of "Photon P1 / resin". The arrow is what says it's a menu.
            HStack(spacing:4) {
                Text(workspace.material?.label ?? "Select material").font(.system(size:13)).lineLimit(1).truncationMode(.tail)
                Image(systemName:"chevron.down").font(.system(size:9,weight:.semibold))
            }.foregroundStyle(.secondary).frame(maxWidth:240).contentShape(Rectangle())
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help("Resin for this plate")
            .disabled(workspace.busyMessage != nil)
            .popover(isPresented:$showingDetails,arrowEdge:.bottom) {
                VStack(alignment:.leading,spacing:10) {
                    if let profile = workspace.material {
                        Text(profile.resin).font(.subheadline.bold())
                        LabeledContent("Layer height",value:"\(profile.layerHeight.formatted()) mm")
                        LabeledContent("Normal exposure",value:"\(profile.exposure.formatted()) s")
                        LabeledContent("Bottom exposure",value:"\(profile.bottomExposure.formatted()) s")
                        LabeledContent("Bottom layers",value:"\(profile.bottomLayers)")
                        LabeledContent("Temperature",value:"\(profile.temperature.formatted()) °C")
                        LabeledContent("Film",value:profile.film)
                        Text("Workshop \(profile.sourceVersion) · \(profile.sourceHash.prefix(10))").foregroundStyle(.secondary)
                        Text("Imported baseline, not calibrated. Preserved with this project; not applied to a printer.")
                            .foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
                    }
                    if let message = workspace.materialLibraryError { Text(message).foregroundStyle(.secondary) }
                }.font(.caption).padding(14).frame(width:300,alignment:.leading)
            }
    }
}

/// A support (tip, pillar, foot) or a brush, with a small plus or minus.
private struct SupportActionIcon: View {
    let action: SupportAction
    var body: some View {
        ZStack(alignment:.bottomTrailing) {
            Group {
                if action.isBrush { Image(systemName:"paintbrush.pointed.fill").font(.system(size:14)) }
                else { SupportGlyph().frame(width:12,height:17) }
            }.frame(width:20,height:20,alignment:.leading)
            Image(systemName:action.adds ? "plus" : "minus").font(.system(size:8,weight:.black))
        }.frame(width:24,height:20)
    }
}
private struct SupportGlyph: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path(), c = r.midX
        // Tip narrowing up to the part, a thin pillar, then a wide foot on the pad.
        p.addLines([CGPoint(x:c-0.6,y:r.minY),CGPoint(x:c+0.6,y:r.minY),CGPoint(x:c+1.6,y:r.minY+r.height*0.28),
                    CGPoint(x:c+1.1,y:r.minY+r.height*0.32),CGPoint(x:c+1.1,y:r.maxY-r.height*0.16),
                    CGPoint(x:r.maxX,y:r.maxY-r.height*0.16),CGPoint(x:r.maxX,y:r.maxY),CGPoint(x:r.minX,y:r.maxY),
                    CGPoint(x:r.minX,y:r.maxY-r.height*0.16),CGPoint(x:c-1.1,y:r.maxY-r.height*0.16),
                    CGPoint(x:c-1.1,y:r.minY+r.height*0.32),CGPoint(x:c-1.6,y:r.minY+r.height*0.28)])
        p.closeSubpath()
        return p
    }
}

/// One line per problem, so a warning can't be mistaken for ordinary information.
private struct SupportWarningList: View {
    let warnings: [String]
    var body: some View {
        ForEach(warnings,id:\.self) { warning in
            HStack(alignment:.firstTextBaseline,spacing:6) {
                Image(systemName:"exclamationmark.triangle.fill").font(.system(size:10))
                Text(warning).font(.system(size:11)).fixedSize(horizontal:false,vertical:true)
            }.foregroundStyle(AppTheme.warning)
        }
    }
}

/// Options for the Supports tool: what a click does, and what's been changed on this part.
private struct SupportToolPanel: View {
    @ObservedObject var workspace: Workspace
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            if let part = workspace.supportEditTarget {
                Text("Edit supports · \(part.name)").font(.system(size:12,weight:.semibold)).lineLimit(1).truncationMode(.middle)
                if part.supports?.enabled == false {
                    Text("Supports are off for this part.").font(.system(size:11)).foregroundStyle(.secondary)
                    Button("Turn on") { workspace.setEditedSupportsEnabled(true) }.buttonStyle(SurfaceButtonStyle())
                } else {
                    note(workspace.supportToolNote ?? workspace.supportAction.hint,warn:workspace.supportToolNote != nil)
                    footer(part.supports?.edits ?? .init())
                }
            } else {
                Text("Edit supports").font(.system(size:12,weight:.semibold))
                note(workspace.selection.isEmpty ? "Click a part to edit its supports." : "Select just one part to edit its supports.",warn:false)
            }
            confirmation
        }.padding(14).frame(width:280,alignment:.leading)
            .background(AppTheme.panelBackground,in:RoundedRectangle(cornerRadius:12))
            .overlay { RoundedRectangle(cornerRadius:12).strokeBorder(AppTheme.propertySeparator,lineWidth:1).allowsHitTesting(false) }
    }
    private var confirmation: some View { EditToolConfirmation(workspace:workspace) }
    private func note(_ text: String,warn: Bool) -> some View {
        Text(text).font(.system(size:11)).foregroundStyle(warn ? AppTheme.warning : Color.secondary)
            .fixedSize(horizontal:false,vertical:true)
    }
    @ViewBuilder private func footer(_ edits: SupportEdits) -> some View {
        if !edits.isEmpty {
            Text(summary(edits)).font(.system(size:11)).foregroundStyle(.secondary).lineLimit(2)
        }
    }
    private func summary(_ edits: SupportEdits) -> String {
        var parts: [String] = []
        if !edits.pins.isEmpty { parts.append("\(edits.pins.count) added") }
        if !edits.removed.isEmpty { parts.append("\(edits.removed.count) removed") }
        if !edits.stamps.isEmpty { parts.append("Painted") }
        return parts.joined(separator:" · ")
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
        let component: TransformReset.Component = tool == .scale ? .scale : (tool == .rotate ? .rotate : .move)
        return TransformReset.canApply(to: workspace.objects, selection: workspace.selection, component: component)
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
            case .select, .move, .supports, .holes: vector(\.position, unit: "mm")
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
        }.buttonStyle(SurfaceButtonStyle(background:AppTheme.subtleSurface,cornerRadius:HeaderControlMetrics.cornerRadius))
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
    private func editButton(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 12)).frame(maxWidth: .infinity,minHeight: 26).contentShape(Rectangle())
        }.buttonStyle(SurfaceButtonStyle(background: AppTheme.controlBackground,selected: selected))
    }
    var body: some View {
        PrintSettingsCard {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Supports")
                    Text(selectionTitle).font(.system(size: 10, weight: .regular)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Button { workspace.supportSettingsOpen = false } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).frame(width: 20, height: 20).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(.secondary).help("Close").accessibilityLabel("Close support settings")
            }
        } content: {
            VStack(alignment: .leading, spacing: 14) {
            if workspace.selectedSupportsMixed {
                Text("Mixed settings · A change applies to that value on every selected object.")
                    .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 12) {
                presetPicker
                groupDivider
                VStack(spacing: 8) {
                    field("Tip diameter", \.tipRadius, unit: "mm", scale: 2)
                        .help("Baseline contact diameter. Contacts that carry more load get larger tips; ordinary coverage gets smaller ones.")
                    field("Pillar diameter", \.pillarRadius, unit: "mm", scale: 2)
                    field("Spacing", \.spacing, unit: "mm")
                    field("Lift above pad", \.elevation, unit: "mm")
                    field("Overhang angle", \.overhangAngle, unit: "°")
                        .help("Downward faces up to this angle use full support density. Steeper faces retain more widely spaced contacts.")
                    HStack {
                        Text("Share pillars")
                        Spacer()
                        Toggle("Share pillars", isOn: supportBinding(\.bundling))
                            .labelsHidden().toggleStyle(AccentSwitchStyle()).controlSize(.mini)
                    }.help("Lets nearby tall supports join one thicker pillar, using less resin and a smaller pad.")
                    HStack {
                        Text("Brace tall pillars")
                        Spacer()
                        Toggle("Brace tall pillars", isOn: supportBinding(\.bracing))
                            .labelsHidden().toggleStyle(AccentSwitchStyle()).controlSize(.mini)
                    }
                    HStack {
                        Text("Scraper edge")
                        Spacer()
                        Toggle("Scraper edge",isOn: supportBinding(\.padBevel))
                            .labelsHidden().toggleStyle(AccentSwitchStyle()).controlSize(.mini)
                    }.help("Tapers the solid pad toward its bottom to provide a small removal lip. Preserves the upper support footprint and the footing under each pillar.")
                }
            }.disabled((!workspace.editedSupportsEnabled && !workspace.selectedSupportsMixed) || workspace.busyMessage != nil)
            groupDivider
            VStack(spacing: 6) {
                if workspace.selectionHasSupportEdits {
                    editButton("Clear Custom Edits",selected: false,action: workspace.clearSupportEdits)
                        .disabled(workspace.busyMessage != nil)
                        .help("Remove your added, removed and painted supports from the selection")
                }
            }
            let report = workspace.selectedSupportReport
            if let report {
                Text(report.summary).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                SupportWarningList(warnings: report.warnings)
            }
            // Planning only needs a mention when there are no numbers to show yet.
            if let message = workspace.supportMessage, report == nil || !workspace.supportPlanning {
                Text(message).font(.system(size: 11))
                    .foregroundStyle(workspace.supportPlanning ? Color.secondary : Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            }.font(.caption)
        }
    }
    private var selectionTitle: String {
        let selected = workspace.selectedObjects
        return selected.count == 1 ? selected[0].name : "\(selected.count) objects selected"
    }
    /// Light, Medium and Heavy change contact density and sizing. Edited values appear as Custom.
    private var presetPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 2) {
                ForEach(SLASupports.Settings.Preset.allCases) { preset in
                    Button {
                        NSApp.keyWindow?.makeFirstResponder(nil)
                        let settings = Workspace.settings(for: preset,keeping: workspace.editedSupportSettings)
                        workspace.editSupportSettings { $0 = settings }
                    } label: {
                        Text(preset.rawValue).font(.system(size: 11)).frame(maxWidth: .infinity).frame(height: 24).contentShape(Rectangle())
                    }
                    .buttonStyle(SurfaceButtonStyle(cornerRadius: 6, selected: presetLabel == preset.rawValue))
                    .accessibilityAddTraits(presetLabel == preset.rawValue ? .isSelected : [])
                }
            }.padding(2).background(AppTheme.panelInputBackground, in: RoundedRectangle(cornerRadius: 7))
            if SLASupports.Settings.Preset(rawValue: presetLabel) == nil {
                Text(presetLabel == "Mixed" ? "Mixed levels" : "Custom values").font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
    }
    private var presetLabel: String {
        let names = Set(workspace.selectedObjects.compactMap { $0.supports?.settings.displayName })
        return names.count > 1 ? "Mixed" : workspace.editedSupportSettings.displayName
    }
    private func supportBinding<T>(_ path: WritableKeyPath<SLASupports.Settings, T>) -> Binding<T> {
        Binding(get: { workspace.editedSupportSettings[keyPath: path] }, set: { value in workspace.editSupportSettings { $0[keyPath: path] = value } })
    }
    private var groupDivider: some View {
        Rectangle().fill(AppTheme.propertySeparator).frame(height:1)
    }
    private func field(_ label: String, _ path: WritableKeyPath<SLASupports.Settings, Double>, unit: String, scale: Double = 1) -> some View {
        HStack {
            Text(label)
            Spacer(minLength: 12)
            let mixed = workspace.supportValueIsMixed(path)
            SupportNumberInput(value: Binding(get: { workspace.editedSupportSettings[keyPath: path] * scale },
                                               set: { value in
                                                   // Leaving a Mixed field untouched must not flatten the objects' values.
                                                   if mixed, value == workspace.editedSupportSettings[keyPath: path] * scale { return }
                                                   workspace.editSupportSettings { $0[keyPath: path] = value / scale }
                                               }),
                               label: label,unit:unit,mixed:mixed)
        }
    }
}


private struct SupportNumberInput: View {
    @Binding var value: Double
    let label: String
    let unit: String
    var mixed = false
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing:4) {
            TextField("",value:$value,format:.number.precision(.fractionLength(0...2)))
                .textFieldStyle(.plain).multilineTextAlignment(.trailing)
                .foregroundStyle(mixed && !focused ? Color.clear : Color.primary).focused($focused).accessibilityLabel(label)
                .overlay(alignment: .trailing) {
                    if mixed && !focused { Text("Mixed").foregroundStyle(.secondary).allowsHitTesting(false) }
                }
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
        let tint = AppTheme.textColor.withAlphaComponent(isEnabled ? (objectVisible ? 0.85 : 0.5) : 0.3)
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
