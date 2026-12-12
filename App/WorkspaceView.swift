import SwiftUI
import ResinroomCore
import UniformTypeIdentifiers

struct WorkspaceView: View {
    @AppStorage(InterfaceUnit.key) private var interfaceUnit = InterfaceUnit.millimeters.rawValue
    /// Read here (not from UserDefaults) so every length shown redraws when the unit changes.
    private var unit: InterfaceUnit { InterfaceUnit(rawValue: interfaceUnit) ?? .millimeters }
    @ObservedObject var workspace: Workspace
    @ObservedObject var printers: PrinterStore
    @ObservedObject var preview: PrintPreview
    @State private var importUnit: ImportUnit = .millimeters
    @State private var objectsPanelExpanded = true
    @State private var partPanel: PartInspectorPanel?
    @Environment(\.interfaceSize) private var interfaceSize
    private var prepareToolbarHeight: CGFloat { 40 + 2 * interfaceSize.extra }
    private var toolbarButtonWidth: CGFloat { 27 + 2 * interfaceSize.extra }
    private var toolbarButtonHeight: CGFloat { 24 + 2 * interfaceSize.extra }
    /// Everything standing alone in the Prepare toolbar (the X/Y/Z boxes, the axes switch, Arrange, Center, Drop,
    /// Auto-Prepare) is as tall as the tool group's strip: its 24-point buttons plus 2 points of strip above and below.
    private var toolbarControlHeight: CGFloat { 28 + 2 * interfaceSize.extra }
    private var headerControlHeight: CGFloat { HeaderControlMetrics.height + 2 * interfaceSize.extra }
    @GestureState private var partRailDrag: DragGesture.Value?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var partRailGripHovered = false
    @AppStorage("partRailDockRight") private var partRailDockRight = false
    @AppStorage("partRailTop") private var partRailTop = 12.0
    @State private var renamingObject: UUID?
    @State private var renameDraft = ""
    @FocusState private var renameFocused: Bool
    @FocusState private var objectListFocused: Bool
    @State private var objectSelectionAnchor: UUID?
    /// Objects list drag: where each row is, what's being dragged and where it would land.
    @State private var objectRowFrames: [UUID: CGRect] = [:]
    @State private var objectListDrag: ObjectListDrag?
    /// The row under the pointer, and whether the copy cursor is up (Option held over a row, or while dragging).
    @State private var hoveredObjectRow: UUID?
    @State private var copyCursorShown = false
    @State private var modifierMonitor: Any?
    @State private var escapeMonitor: Any?
    @State private var objectSelectionCursor: UUID?
    @AppStorage("objectsPanelWidth") private var objectsWidth = 260.0
    private var objectSidebarWidth: Double { min(300, max(180, objectsWidth)) }
    @ObservedObject private var shortcuts = ShortcutSettings.shared
    @State private var guideHeight: CGFloat = 0
    @State private var estimateHeight: CGFloat = 0
    @State private var prepareEstimate: PrepareEstimate?
    @State private var lastEstimateValues: EstimateValues?
    @State private var estimateDetailsOpen = false
    @State private var estimateHovered = false
    @State private var exportCheckOpen = false
    @State private var exportAfterCheck = false
    /// Print options for the next send, remembered between sends (defaults are the P1's options before Resinroom).
    @State private var printOptions = Self.savedPrintOptions
    @State private var moreOptionsOpen = false
    /// The issue the Objects pill last went to, so the next click moves on.
    @State private var issueMarksHidden = false
    @State private var priceText = ""
    @AppStorage(ResinCost.storageKey) private var priceOverridesJSON = "{}"
    private let viewportCornerInset: CGFloat = 20

    private struct EstimateRequest: Equatable {
        let revision: UUID
        let supportsReady: Bool
    }

    private struct PrepareEstimate {
        let revision: UUID
        let seconds: Double
        let volume: Double?
        /// The breakdown behind the totals, for the details popover.
        let parts: Double, supports: Double?
        let layers: Int, height: Double, thickness: Double
    }

    private struct EstimateValues: Equatable {
        let document: UUID
        var seconds: Double?
        var volume: Double?
    }

    private var enabledHoleTarget: UUID? {
        guard let part = workspace.supportEditTarget, part.adjustments.holes?.enabled == true else { return nil }
        return part.id
    }

    private var showsTransformGuide: Bool {
        workspace.tool.isTransform && !workspace.transformHidden && !workspace.selection.isEmpty && workspace.busyMessage == nil && !layerCut
    }
    /// While cut at a layer, the corner that shows a tool's keys shows the layer and its keys instead.
    private var showsLayerGuide: Bool { layerCut && preview.layerCount > 0 }
    /// The model is cut at a layer from the layer bar. Editing waits until the cut is lifted.
    /// An opened print file always shows its current layer, since it has no parts to show.
    private var layerCut: Bool {
        (viewingFile || (preview.cutActive && (preview.plate != nil || preview.heldCut != nil) && !workspace.showExternalPrint))
    }
    private var viewingFile: Bool { workspace.showExternalPrint && preview.file != nil }
    /// Parts moved in the cut view and the slice picture hasn't caught up: the cut faces come from the parts.
    private var liveCut: Bool { layerCut && !viewingFile && workspace.cutMoved }
    /// The slice picture shows the plate as it is now.
    private var cutCurrent: Bool { preview.matches(workspace.plateRevision) && preview.heldCut == nil && preview.image != nil }
    private var showsPlateTools: Bool { !workspace.visibleObjects.isEmpty || viewingFile }

    private let prepareMessageBottomInset: CGFloat = 50

    var body: some View {
        VStack(spacing: 0) {
            // Left: your choices for this plate. Right: send it, or what the printer is doing with the last one.
            HStack(spacing: 8) {
                HeaderPrinterControl(store: printers, printer: printers.link, status: printers.status)
                HeaderMaterialControl(workspace: workspace)
                Spacer(minLength: 16)
                HeaderSendControl(store: printers, model: printers.status, plateProblem: sendPlateProblem,
                                  resinMissing: workspace.material == nil,
                                  chooseResin: { workspace.resinPickerRequest += 1 }) {
                    printers.status.markSeen()
                    PrintNotifications.requestPermission() // Asked once, so a finished or failed print can say so.
                    workspace.requestSend()
                }
            }
            .padding(.leading, 60)
            .frame(maxHeight: .infinity)
            // The right edge lines up with the Prepare tool strip below; the left leaves room for the window buttons.
            .padding(.leading, 22).padding(.trailing, toolbarEdgeInset)
            .frame(height: 56 + 2 * interfaceSize.extra)
            .background(WindowDragArea())
            AppTheme.propertySeparator.frame(height: 1)
            prepareWorkspace
        }

        // Prepare slices in the background too, after a short pause, so the layer bar and checks stay current. It uses
        // Prepare's supports once they're ready, so a part that only slid or spun keeps its supports here as well.
        .task(id: workspace.showExternalPrint ? "" : workspace.plateRevision.uuidString + "\(workspace.supportsCurrent)") {
            guard !workspace.showExternalPrint else { return }
            // Runs again as soon as they're ready; if they never are (a planning error), slice anyway after a while.
            try? await Task.sleep(for: workspace.showSupports && !workspace.supportsCurrent ? .seconds(5) : .milliseconds(400))
            if !Task.isCancelled {
                preview.slicePlate(objects: workspace.onPlateObjects, material: workspace.material,
                                   settings: nil, supports: workspace.currentSupportPlan,
                                   revision: workspace.plateRevision)
            }
        }
        // Pieces the full-resolution check finds starting in mid-air get a support of their own (see `fixIslands`).
        .onChange(of: preview.isChecking) { _, checking in
            guard !checking, !workspace.showExternalPrint, preview.plate != nil, preview.matches(workspace.plateRevision) else { return }
            workspace.fixIslands(preview.issues.filter { $0.message.contains("unsupported island") }
                .compactMap { preview.modelPoint($0.location, layer: $0.layer) })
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
                Text((workspace.pendingImport?.lastPathComponent ?? "") + (workspace.pendingImportOthers > 0 ? " and \(workspace.pendingImportOthers) more" : ""))
                    .foregroundStyle(.secondary)
                Text(workspace.pendingImportOthers > 0
                     ? "STL and OBJ don’t reliably specify units. Choose the units used when these files were exported."
                     : "STL and OBJ don’t reliably specify units. Choose the units used when this file was exported.").fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    Text("Source units")
                    NeutralDropdown(selection: Binding(get: { importUnit.rawValue },
                                                       set: { if let unit = ImportUnit(rawValue: $0) { importUnit = unit } }),
                                    options: ImportUnit.allCases.map { DropdownOption($0.rawValue) },label: "Source units")
                }
                HStack {
                    DialogActionButton(title: "Cancel", kind: .plain, action: workspace.skipPendingImport).keyboardShortcut(.cancelAction)
                    Spacer()
                    DialogActionButton(title: "Import", kind: .primary) { workspace.confirmPendingImport(unit: importUnit) }
                        .keyboardShortcut(.defaultAction)
                }
            }.padding(28).frame(width: 400)
        }
        .onChange(of: workspace.exportRequest) { _, _ in
            // Sending to a printer always opens the sheet: it holds the print options.
            if !checksPending && plateChecks.isEmpty && !sendsToPrinter { runExport() } else { exportCheckOpen = true }
        }
        .sheet(isPresented: $exportCheckOpen, onDismiss: {
            // After the sheet has fully gone: the next step is a modal alert, which would otherwise stall its dismissal.
            if exportAfterCheck { exportAfterCheck = false; runExport() }
        }) { exportCheckSheet.closesOnOutsideClick { exportCheckOpen = false } }
        .alert("Print file", isPresented: Binding(get: { preview.errorMessage != nil }, set: { if !$0 { preview.errorMessage = nil } })) {
            Button("OK") {
                preview.errorMessage = nil
                if preview.file == nil { workspace.showExternalPrint = false } // The file didn't open; back to the plate.
            }
        } message: { Text(preview.errorMessage ?? "") }
        .alert("Resinroom", isPresented: Binding(get: { workspace.errorMessage != nil }, set: { if !$0 { workspace.errorMessage = nil } })) {
            Button("OK") { workspace.errorMessage = nil }
        } message: { Text(workspace.errorMessage ?? "") }
    }

    private var prepareWorkspace: some View {
        HStack(spacing: 0) {
            DockedSidebar(width: $objectsWidth, visible: $objectsPanelExpanded,
                          range: 180...300, defaultWidth: 260, trailing: false, title: "objects", flushEdge: true) {
                sidebar.frame(width: objectSidebarWidth).background(AppTheme.background)
                    .disabled(workspace.showExternalPrint).opacity(workspace.showExternalPrint ? 0.4 : 1)
            }
            VStack(spacing: 0) {
                toolStrip.background(AppTheme.background)
                    .disabled(workspace.showExternalPrint).opacity(workspace.showExternalPrint ? 0.4 : 1)
                Color.clear.frame(height: 1)
                HStack(spacing: 0) {
                ZStack {
                    MetalViewport(workspace: workspace,
                                  clipHeight: layerCut ? preview.shownCut?.height : nil,
                                  sectionImage: layerCut && !liveCut ? preview.shownCut?.image : nil,
                                  sectionDetail: layerCut && !liveCut ? preview.shownCut?.detail : nil,
                                  sectionDetailRect: preview.shownCut?.detailRect,
                                  previewSupports: layerCut ? preview.shownCut?.supports : nil,
                                  previewLift: preview.shownCut?.lift ?? Float(preview.plate?.lift ?? 0),
                                  liveCut: liveCut,
                                  cutLayer: preview.layerIndex,
                                  hidesObjects: workspace.showExternalPrint,
                                  onExitCut: viewingFile ? nil : { preview.setCut(nil) },
                                  onStepLayer: { preview.step($0) },
                                  onStepIssue: { PlateChecks.jumpToIssue(direction: $0, workspace: workspace, preview: preview) },
                                  issueMarks: plateChecks.compactMap { check in
                                      guard check.point != nil || !check.outline.isEmpty else { return nil }
                                      return IssueMark(id: PlateChecks.markID(check), point: check.point, isError: check.isError,
                                                       title: check.title, advice: check.advice, layers: check.layers,
                                                       outline: check.outline, dashed: check.dashed, anchor: check.anchor)
                                  },
                                  issueMarksHidden: issueMarksHidden && layerCut,
                                  onSelectIssue: { id in
                                      if let check = plateChecks.first(where: { PlateChecks.markID($0) == id }) { focus(check) }
                                  },
                                  onToggleIssueMarks: {
                                      guard plateChecks.contains(where: { $0.layer != nil }) else { return }
                                      issueMarksHidden.toggle()
                                  })
                        .id(workspace.documentRevision)
                    if workspace.objects.isEmpty && workspace.busyMessage == nil && !workspace.showExternalPrint {
                        // An empty plate: a bar along the bottom, like the other toasts, so the plate looks as it will with
                        // a model on it.
                        HStack(spacing: 8) {
                            Image(systemName: "square.and.arrow.down").interfaceFont(13).foregroundStyle(.secondary)
                            Text("Drop models on the plate").interfaceFont(12).foregroundStyle(.secondary)
                                .padding(.trailing, 6)
                            Button(action: workspace.chooseImport) {
                                Text("Import Model…").interfaceFont(12, weight: .medium)
                                    .padding(.horizontal, 10 + interfaceSize.extra).padding(.vertical, 5 + interfaceSize.extra / 2)
                            }.buttonStyle(SurfaceButtonStyle(selected: true, primary: true))
                            Button("Open Project…", action: workspace.openProject).interfaceFont(12)
                                .buttonStyle(NeutralButtonStyle())
                        }
                        .padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 8)
                        .background(AppTheme.panelBackground, in: RoundedRectangle(cornerRadius: 12))
                        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(AppTheme.propertySeparator) }
                        .padding(.bottom, prepareMessageBottomInset)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    }
                    if showsTransformGuide {
                        TransformKeyGuide(tool: workspace.tool, instant: workspace.instantTransformActive, local: workspace.gizmoLocal)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { guideHeight = $0 }
                            .padding(viewportCornerInset)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                            .allowsHitTesting(false)
                    }
                    if showsLayerGuide {
                        LayerKeyGuide(layer: preview.layerIndex, count: preview.layerCount, closesFile: viewingFile,
                                      hasIssues: plateChecks.contains { $0.layer != nil },
                                      marksHidden: issueMarksHidden,
                                      onIssueLayer: plateChecks.contains { $0.layers?.contains(preview.layerIndex) == true })
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { guideHeight = $0 }
                            .padding(viewportCornerInset)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                            .allowsHitTesting(false)
                    }
                    if workspace.showExternalPrint { printFileBanner }
                    if showsPlateTools {
                        prepareEstimateView
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { estimateHeight = $0 }
                            // Flush with the camera toolbar's right edge.
                            .padding(.trailing, ViewportView.cameraButtonCenterFromRight - partRailMetrics.width / 2)
                            // The hover backing reaches below the text; the text itself sits on the key guide's line.
                            .padding(.bottom, viewportCornerInset - estimateBackingInset)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    }
                    // The part tools stay open while cut at a layer, to fix a warning where it shows.
                    if workspace.busyMessage == nil, !viewingFile, !workspace.selectedObjects.isEmpty || workspace.tool.editsPart {
                        partInspector
                    }
                    if let summary = workspace.preparationSummary,
                       summary.revision == workspace.plateRevision,
                       workspace.busyMessage == nil, workspace.operationNotice == nil {
                        preparationResult(summary)
                            .modifier(PreparationCountdown(duration: summary.reviewCount > 0 ? 8 : 4) {
                                guard workspace.preparationSummary?.id == summary.id else { return }
                                workspace.dismissPreparationSummary()
                            })
                            .id(summary.id)
                            .padding(.bottom, prepareMessageBottomInset)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            .transition(.opacity)
                    } else if let notice = workspace.operationNotice {
                        Text(notice.text).interfaceFont(12)
                            .padding(10).background(AppTheme.panelBackground, in: RoundedRectangle(cornerRadius: 8))
                            .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            .onDisappear {
                                if workspace.operationNotice?.id == notice.id { workspace.operationNotice = nil }
                            }
                            .task(id: notice.id) {
                                try? await Task.sleep(for: .seconds(notice.seconds))
                                if !Task.isCancelled, workspace.operationNotice?.id == notice.id { workspace.operationNotice = nil }
                            }
                    }
                    // Its own view so it watches the printer status itself (this view doesn't redraw for it).
                    LocalNetworkToastHost(model: printers.status)
                        .padding(.bottom, prepareMessageBottomInset)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    if let message = workspace.busyMessage ?? workspace.savingMessage {
                        let importing = message.hasPrefix("Importing")
                        HStack(spacing: 12) {
                            if !importing { ProgressView().controlSize(.small) }
                            Text(message)
                            if importing || message.hasPrefix("Slicing") || message.hasPrefix("Auto-preparing") { Button("Cancel", action: workspace.cancelJob) }
                        }.padding(16).padding(.bottom, importing ? 6 : 0)
                            // Importing: a bar along the toast's bottom that fills as the file is read, or slides when the
                            // importer can't say how far it is. As an overlay it takes the toast's width, never more.
                            .overlay(alignment: .bottom) {
                                if importing {
                                    MiniProgress(value: workspace.importProgress ?? 0, fill: AppTheme.label, working: workspace.importProgress == nil)
                                        .animation(.linear(duration: 0.15), value: workspace.importProgress)
                                        .padding(.horizontal, 16).padding(.bottom, 12)
                                }
                            }
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                            .padding(.bottom, prepareMessageBottomInset)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .coordinateSpace(name: "prepareViewport")
                // Always there, so the 3D view keeps its size when the first model arrives.
                LayerBar(preview: preview,
                         issues: plateChecks.compactMap { check in check.layers.map { ($0, check.isError) } },
                         enabled: showsPlateTools)
                    .padding(.vertical, 8)
                    .background(AppTheme.background)
                }
            }
        }
        .overlay(alignment: .top) {
            AppTheme.propertySeparator.frame(height: 1)
                .padding(.top, prepareToolbarHeight)
                .allowsHitTesting(false)
        }
        .task(id: EstimateRequest(revision: workspace.plateRevision,
                                  supportsReady: !workspace.showSupports || workspace.supportEstimateRevision == workspace.plateRevision)) {
            await refreshPrepareEstimate()
        }
        .onChange(of: workspace.importCount) { _, _ in if !viewingFile { preview.setCut(nil) } }
        .onChange(of: cutCurrent) { _, current in if current { workspace.cutMoved = false } }
        .onChange(of: layerCut) { _, cut in
            if !cut { issueMarksHidden = false }
            // The transform gizmo goes away in the slice view and comes back when it ends.
            if cut, !viewingFile, workspace.tool.isTransform { workspace.transformHidden = true }
            if !cut { workspace.transformHidden = false }
        }
        .onChange(of: currentEstimateValues, initial: true) { _, values in
            lastEstimateValues = estimateValues(retaining: values)
        }
        .onChange(of: workspace.tool) { previous, tool in
            if tool == .supports { partPanel = .supports }
            else if tool == .holes { partPanel = .holes }
            else if previous == .holes, partPanel == .holes, enabledHoleTarget != nil { partPanel = nil }
        }
        .onChange(of: enabledHoleTarget) { previous, target in
            guard partPanel == .holes else { return }
            if previous != nil, workspace.tool == .holes { workspace.confirmSupportEdits() }
            if target != nil { workspace.tool = .holes }
        }
        .onChange(of: workspace.supportsPanelRequest) { _, _ in partPanel = .supports }
        .onChange(of: workspace.selectedStep) { _, step in
            if step == .hollow {
                if workspace.tool.editsPart { workspace.confirmSupportEdits() }
                partPanel = .hollow
            }
            if step == .holes { partPanel = .holes }
        }
    }

    private func refreshPrepareEstimate() async {
        let revision = workspace.plateRevision
        let objects = workspace.onPlateObjects
        guard !objects.isEmpty, !objects.contains(where: \.hollowIsPending) else { return }
        let material = workspace.material
        let plans = !workspace.showSupports || workspace.supportEstimateRevision == revision
            ? workspace.supportEntries.filter { $0.request.objects.allSatisfy(Workspace.isOnPlate) }.map(\.plan) : nil
        do {
            try await Task.sleep(for: .milliseconds(180))
            let worker = Task.detached(priority: .utility) { () throws -> PrepareEstimate? in
                let thickness = material?.layerHeight ?? 0.05
                guard thickness.isFinite, (0.01...0.2).contains(thickness) else { return nil }
                var height = 0.0
                for object in objects {
                    try Task.checkCancellation()
                    let bounds = object.worldBounds
                    guard BuildPlate.contains(bounds) else { return nil }
                    height = max(height, Double(bounds.maximum.z) + SupportScene.lift(for: object, defaults: nil))
                }
                guard height.isFinite, height <= Double(BuildPlate.size.z) + 0.001 else { return nil }
                let layers = max(1, Int(ceil(height / thickness)))
                let seconds = PrintEstimate.seconds(layers: layers, material: material)
                let parts = try PrintEstimate.modelMillilitres(objects)
                let supports = plans.map { $0.reduce(0) { $0 + SLASupports.volume($1) } }
                return PrepareEstimate(revision: revision, seconds: seconds, volume: supports.map { parts + $0 },
                                       parts: parts, supports: supports, layers: layers, height: height, thickness: thickness)
            }
            let result = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled, workspace.plateRevision == revision else { return }
            prepareEstimate = result
        } catch {
            // A newer plate or a tab switch cancels the old estimate.
        }
    }

    private var currentEstimateValues: EstimateValues? {
        if viewingFile {
            return EstimateValues(document: workspace.documentRevision, seconds: preview.estimatedSeconds, volume: preview.estimatedVolume)
        }
        guard !workspace.visibleObjects.isEmpty else { return nil }
        let revision = workspace.plateRevision
        let sliced = preview.estimates(for: revision)
        let quick = prepareEstimate?.revision == revision ? prepareEstimate : nil
        return EstimateValues(document: workspace.documentRevision,
                              seconds: sliced.seconds ?? quick?.seconds,
                              volume: sliced.volume ?? quick?.volume)
    }

    private func estimateValues(retaining current: EstimateValues?) -> EstimateValues? {
        guard var current else { return nil }
        if let lastEstimateValues, lastEstimateValues.document == current.document {
            current.seconds = current.seconds ?? lastEstimateValues.seconds
            current.volume = current.volume ?? lastEstimateValues.volume
        }
        return current
    }

    /// An opened print file shows read-only in Prepare; closing it brings the plate back.
    private var printFileBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "doc").foregroundStyle(.secondary)
            Text(preview.name).lineLimit(1).truncationMode(.middle)
            Text("Read-only").foregroundStyle(.secondary)
            Button("Close") {
                workspace.showExternalPrint = false
                preview.setCut(nil)
            }
            .keyboardShortcut(.cancelAction)
        }
        .interfaceFont(12)
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(AppTheme.panelBackground, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .padding(.top, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var plateChecks: [PlateCheck] { PlateChecks.list(workspace: workspace, preview: preview) }
    private var checksPending: Bool {
        preview.isOpening || preview.isChecking || (!viewingFile && !preview.matches(workspace.plateRevision))
    }

    private func focus(_ check: PlateCheck) {
        if let layer = check.layer { preview.setCut(layer) }
        else {
            preview.setCut(nil)
            if let part = check.part {
                workspace.select(part)
                if check.kind == .offPlate { workspace.frameSelection() } // It may be well out of view.
            }
        }
        NSApp.keyWindow?.focusViewport()
    }

    /// On the next pass of the run loop: it shows modal alerts, which can't run inside a SwiftUI update.
    private func runExport() {
        DispatchQueue.main.async {
            let link = printers.link
            if workspace.exportIsSend, link.canSend {
                let options = printOptions
                workspace.exportPrint(printer: printers.selected?.name) { file, name, preview, done in
                    link.sendPrint(file, name: name, preview: preview, options: options, done: done)
                }
            }
            else { workspace.exportPrint(printer: printers.selected?.name) }
        }
    }

    /// Before exporting: time, resin and cost, and anything still worth a look. Each issue opens where it is.
    private var exportCheckSheet: some View {
        let checks = plateChecks, groups = PlateChecks.grouped(checks)
        let values = estimateValues(retaining: currentEstimateValues)
        let cost = resinCost(values?.volume)
        // Sending keeps one heading: the yellow rows and the Review button already say there's something to look at.
        let heading = workspace.exportIsSend ? "Send to printer"
            : checks.isEmpty ? (checksPending ? "Checking the plate…" : "Ready to export")
            : groups.count == 1 ? "1 thing to check" : "\(groups.count) things to check"
        func tile(_ label: String, _ value: String) -> some View {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).interfaceFont(11).foregroundStyle(.secondary)
                Text(value).interfaceFont(14).monospacedDigit().lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(AppTheme.controlBackground.opacity(0.5), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        return VStack(alignment: .leading, spacing: 14) {
            Text(heading).interfaceFont(15, weight: .medium)
            HStack(spacing: 8) {
                tile("Time", values?.seconds.map(hoursAndMinutes) ?? "–")
                tile("Resin", values?.volume.map(millilitres) ?? "–")
                tile("Cost", cost.map { $0.formatted(.currency(code: "USD")) } ?? "–")
            }
            if !checks.isEmpty {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(groups, id: \.first?.id) { group in
                            let check = group[0]
                            CheckRow(check: check, place: checkPlace(group)) { exportCheckOpen = false; focus(check) }
                        }
                    }
                }
                .frame(maxHeight: 220).fixedSize(horizontal: false, vertical: true)
            }
            if sendsToPrinter { printOptionsSection }
            HStack(spacing: 8) {
                DialogActionButton(title: "Cancel", kind: .plain) { exportCheckOpen = false }.keyboardShortcut(.cancelAction)
                Spacer()
                if checks.isEmpty {
                    DialogActionButton(title: sendsToPrinter ? "Send" : workspace.exportIsSend ? "Send…" : "Export…", kind: .primary) { exportAfterCheck = true; exportCheckOpen = false }
                        .keyboardShortcut(.defaultAction)
                } else {
                    if workspace.onPlateObjects.count == workspace.visibleObjects.count {
                        // Outlined like Cancel, so Review stays the one filled button.
                        DialogActionButton(title: sendsToPrinter ? "Send Anyway" : workspace.exportIsSend ? "Send Anyway…" : "Export Anyway…", kind: .plain) { exportAfterCheck = true; exportCheckOpen = false }
                    }
                    DialogActionButton(title: "Review", kind: .primary) { exportCheckOpen = false; focus(groups[0][0]) }.keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        .frame(width: 400)
        .background(AppTheme.panelBackground)
    }

    /// Send goes straight to the printer (not a saved file), so the sheet offers its print options.
    private var sendsToPrinter: Bool { workspace.exportIsSend && printers.link.canSend }

    private static let printOptionsKey = "printOptions.photonP1" // Anycubic LAN start options; the name predates other printers.
    private static var savedPrintOptions: AnycubicLAN.PrintOptions {
        UserDefaults.standard.data(forKey: printOptionsKey).flatMap { try? JSONDecoder().decode(AnycubicLAN.PrintOptions.self, from: $0) }
            ?? AnycubicLAN.PrintOptions()
    }

    /// Time-lapse in view; the rest of Photon Workshop's options folded away.
    /// One quiet card: time-lapse, the other options when open, and Show more/Show less always last. Details are tooltips.
    private var printOptionsSection: some View {
        // A step lighter than the card in dark mode (darker in light): the panel separator matches the card and vanishes.
        func line() -> some View { AppTheme.controlSelection.opacity(0.3).frame(height: 1) }
        func option(_ title: String, _ detail: String, _ value: WritableKeyPath<AnycubicLAN.PrintOptions, Bool>) -> some View {
            HStack(spacing: 10) {
                Text(title).interfaceFont(12)
                Spacer(minLength: 8)
                Toggle(title, isOn: Binding(get: { printOptions[keyPath: value] }, set: { on in
                    printOptions[keyPath: value] = on
                    UserDefaults.standard.set(try? JSONEncoder().encode(printOptions), forKey: Self.printOptionsKey)
                }))
                .labelsHidden().toggleStyle(NeutralSwitchStyle()).controlSize(.mini)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .help(detail)
        }
        return VStack(alignment: .leading, spacing: 0) {
            option("Record a time-lapse", "Saved on the printer", \.timelapse)
            if moreOptionsOpen {
                ForEach(Array(Self.moreOptions.enumerated()), id: \.offset) { _, item in
                    line()
                    option(item.title, item.detail, item.value)
                }
            }
            line()
            Button { withAnimation(.easeOut(duration: 0.15)) { moreOptionsOpen.toggle() } } label: {
                HStack {
                    Text(moreOptionsOpen ? "Show less" : "Show more").interfaceFont(12)
                    Spacer()
                    Image(systemName: moreOptionsOpen ? "chevron.up" : "chevron.down").interfaceFont(10)
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12).padding(.vertical, 9).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .background(AppTheme.controlBackground.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private static let moreOptions: [(title: String, detail: String, value: WritableKeyPath<AnycubicLAN.PrintOptions, Bool>)] = [
        ("Lift plate when done", "Raises the plate out of the vat when the print finishes", \.liftWhenDone),
        ("Pause if it fails", "Pauses when a part comes off the plate or isn't forming", \.pauseOnFailure),
        ("AI detection", "The camera checks the print for problems as it goes", \.aiDetection),
        ("Warm resin first", "Heats the resin before printing", \.warmResin),
        ("Intelligent release", "Lift height follows the measured release force", \.intelligentRelease),
        ("Off compensation", "Light-off time follows how the resin flows", \.offCompensation),
        ("Z bottom compensation", "Truer heights; bottom-layer detail suffers a little", \.bottomCompensation),
    ]

    private func checkPlace(_ group: [PlateCheck]) -> String {
        let check = group[0]
        if group.count > 1 { return "\(group.count) \(check.point != nil ? "spots" : "places")" }
        if let layers = check.layers {
            return layers.count > 1 ? "Layers \(layers.lowerBound + 1)–\(layers.upperBound + 1)" : "Layer \(layers.lowerBound + 1)"
        }
        return check.part.flatMap { id in workspace.objects.first { $0.id == id }?.name } ?? ""
    }

    /// The resin being priced: the plate's chosen resin, or the one recorded in an opened print file.
    private var pricedResin: String? {
        if viewingFile, let file = preview.file { return workspace.materials.first { $0.id == file.activeResin }?.priceKey }
        return workspace.material?.priceKey
    }
    private func resinCost(_ volume: Double?) -> Double? {
        volume.flatMap { volume in
            ResinCost.perKilogram(pricedResin, overrides: priceOverridesJSON).flatMap { PrintEstimate.cost(millilitres: volume, pricePerKilogram: $0) }
        }
    }

    /// Cost, resin and time, icons in their own column. Click for the breakdown and the resin price.
    private var prepareEstimateView: some View {
        let values = estimateValues(retaining: currentEstimateValues)
        let volume = values?.volume.map(millilitres)
        let time = values?.seconds.map(hoursAndMinutes)
        let cost = resinCost(values?.volume).map { $0.formatted(.currency(code: "USD")) }
        let openDetails = { estimateDetailsOpen.toggle() }
        return Grid(horizontalSpacing: 7, verticalSpacing: 5) {
            // Rows as tall as the key guide's key caps, so the bottom lines share a centre line.
            if pricedResin != nil { // No price to show until a resin is chosen.
                GridRow {
                    Image(systemName: "dollarsign.circle").foregroundStyle(.secondary)
                    Text(cost ?? "–")
                }.frame(minHeight: 16)
            }
            GridRow {
                Image(systemName: "drop").foregroundStyle(.secondary)
                Text(volume ?? "–").gridColumnAlignment(.trailing)
            }.frame(minHeight: 16)
            GridRow {
                Image(systemName: "clock").foregroundStyle(.secondary)
                Text(time ?? "–")
            }.frame(minHeight: 16)
        }
        .interfaceFont(12).monospacedDigit().lineLimit(1)
        .padding(.horizontal, 7).padding(.vertical, estimateBackingInset)
        // No backing when open (it read as a grey box in Dark and Light); full strength is enough to show it's open.
        // The whole block is one target, gaps between icons and numbers included.
        .contentShape(RoundedRectangle(cornerRadius: 7))
        .onTapGesture(perform: openDetails)
        // Dim at rest and full on hover, like the camera buttons, so it reads as clickable.
        .opacity(estimateHovered || estimateDetailsOpen ? 1 : 0.7)
        .onHover { estimateHovered = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { openDetails() }
        .accessibilityLabel("Resin \(volume ?? "calculating"), print time \(time ?? "calculating")" + (pricedResin == nil ? "" : ", cost \(cost ?? "unknown")"))
        .popover(isPresented: $estimateDetailsOpen, arrowEdge: .leading) {
            estimateDetails.background(AppTheme.panelBackground)
        }
    }

    private let estimateBackingInset: CGFloat = 5

    private func millilitres(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(value < 10 ? 2 : value < 100 ? 1 : 0)))) mL"
    }

    /// Always hours and two-digit minutes ("0h 45m", "2h 00m"), so the readout keeps its width as the estimate changes.
    private func hoursAndMinutes(_ seconds: Double) -> String {
        let minutes = max(0, Int((seconds / 60).rounded()))
        return "\(minutes / 60)h \(String(format: "%02d", minutes % 60))m"
    }

    private var estimateDetails: some View {
        let quick = prepareEstimate?.revision == workspace.plateRevision ? prepareEstimate : nil
        func row(_ label: String, _ value: String) -> some View {
            GridRow {
                Text(label).foregroundStyle(.secondary)
                Text(value).monospacedDigit().gridColumnAlignment(.trailing)
            }
        }
        return Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 5) {
            if !viewingFile, let quick {
                row("Parts", millilitres(quick.parts))
                row("Supports", workspace.showSupports ? quick.supports.map(millilitres) ?? "Calculating…" : "Off")
                Divider().gridCellUnsizedAxes(.horizontal)
                row("Layers", quick.layers.formatted())
                row("Height", unit.format(Double(quick.height)))
                row("Layer", "\(quick.thickness.formatted(.number.precision(.fractionLength(2...3)))) mm")
            } else {
                Text("Calculating…").foregroundStyle(.secondary)
            }
            Divider().gridCellUnsizedAxes(.horizontal)
            row("Resin", workspace.material?.label ?? "None selected")
            if let resin = pricedResin {
                GridRow {
                    Text("Price").foregroundStyle(.secondary)
                    HStack(spacing: 4) {
                        Text("$").foregroundStyle(.secondary)
                        TextField("Price", text: $priceText)
                            .textFieldStyle(.plain).multilineTextAlignment(.trailing)
                            .padding(.horizontal, 6).frame(width: 64, height: 22)
                            .modifier(PanelInputSurface())
                            .onSubmit { savePrice(for: resin) }
                        Text("/ kg").foregroundStyle(.secondary)
                    }.gridColumnAlignment(.trailing)
                }
                priceNote(for: resin).gridCellColumns(2)
            }
        }
        .interfaceFont(12).lineLimit(1)
        .padding(12)
        .frame(minWidth: 200)
        .fixedSize()
        .background(PopoverFocusHolder())
        .onAppear { priceText = ResinCost.perKilogram(pricedResin, overrides: priceOverridesJSON).map { $0.formatted(.number.precision(.fractionLength(2))) } ?? "" }
        .onDisappear { if let resin = pricedResin { savePrice(for: resin) } }
    }

    /// Your price for a 1 kg bottle wins over the store's; entering the store price clears yours.
    private func savePrice(for resin: String) {
        guard let value = Double(priceText.filter { $0.isNumber || $0 == "." }), value > 0 else { return }
        var all = ResinCost.overrides(priceOverridesJSON)
        all[resin] = value == ResinPrices.perKilogram[resin] ? nil : value
        priceOverridesJSON = ResinCost.json(all)
    }

    @ViewBuilder private func priceNote(for resin: String) -> some View {
        let store = ResinPrices.perKilogram[resin]
        Group {
            if ResinCost.overrides(priceOverridesJSON)[resin] != nil {
                HStack(spacing: 6) {
                    Text("Your price.")
                    if let store {
                        Button("Use store price") {
                            var all = ResinCost.overrides(priceOverridesJSON); all[resin] = nil
                            priceOverridesJSON = ResinCost.json(all)
                            priceText = store.formatted(.number.precision(.fractionLength(2)))
                        }.buttonStyle(.link)
                    }
                }
            } else if store != nil {
                Text(resin.hasPrefix("Elegoo ") ? "Elegoo store price, \(ResinPrices.checkedElegoo)." : "Anycubic store price, \(ResinPrices.checked).")
            } else {
                Text("No store price for this resin. Enter what you paid.")
            }
        }
        .interfaceFont(11).foregroundStyle(.secondary)
    }

    private let partRailMargin: CGFloat = 12
    private var partRailMetrics: ViewportToolbarMetrics { .init(interfaceSize: interfaceSize) }
    private var partRailGripHeight: CGFloat { 18 + interfaceSize.extra }
    private var cameraControlsBottom: CGFloat { ViewportView.cameraControlsBottom(metrics: partRailMetrics) }
    private var partRailHeight: CGFloat {
        partRailGripHeight + partRailMetrics.spacing
            + partRailMetrics.height(for: PartInspectorPanel.allCases.count)
    }

    private func bottomOverlayClearance(onRight: Bool) -> CGFloat {
        let height = onRight ? (workspace.visibleObjects.isEmpty ? 0 : estimateHeight)
                             : (showsTransformGuide || showsLayerGuide ? guideHeight : 0)
        return height > 0 ? height + viewportCornerInset : 0
    }

    private func canDockRailOnRight(in size: CGSize) -> Bool {
        size.height >= cameraControlsBottom + partRailHeight + 2 * partRailMargin + bottomOverlayClearance(onRight: true)
    }

    private func railOrigin(in size: CGSize, onRight: Bool, top: CGFloat) -> CGPoint {
        let minimumY = onRight ? cameraControlsBottom + partRailMargin : partRailMargin
        let maximumY = max(minimumY, size.height - partRailHeight - partRailMargin - bottomOverlayClearance(onRight: onRight))
        let x = onRight ? size.width - ViewportView.cameraButtonCenterFromRight - partRailMetrics.width / 2 : partRailMargin
        return CGPoint(x: x, y: min(maximumY, max(minimumY, top)))
    }

    private var partInspector: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let onRight = partRailDockRight && canDockRailOnRight(in: size)
            let origin = railOrigin(in: size, onRight: onRight, top: partRailTop)
            let rightEdge = railOrigin(in: size, onRight: true, top: partRailTop).x
            let translation = partRailDrag?.translation ?? .zero
            let x = min(max(partRailMargin, rightEdge), max(partRailMargin, origin.x + translation.width))
            let y = min(max(partRailMargin, size.height - partRailHeight - partRailMargin),
                        max(partRailMargin, origin.y + translation.height))
            let cardWidth: CGFloat = 244
            let dragging = partRailDrag != nil
            let cardOnLeft = partRailDrag.map { $0.location.x >= size.width / 2 } ?? onRight
            let dockAnimation: Animation? = !dragging && !reduceMotion ? .easeOut(duration: 0.22) : nil

            ZStack(alignment: .topLeading) {
                if let partPanel {
                    let index = PartInspectorPanel.allCases.firstIndex(of: partPanel) ?? 0
                    let buttonTop = partRailMetrics.padding + partRailGripHeight + partRailMetrics.spacing
                        + CGFloat(index) * (partRailMetrics.buttonHeight + partRailMetrics.spacing)
                    PartCardLayout(
                        viewport: size,
                        origin: CGPoint(x: cardOnLeft ? x - cardWidth - 8 : x + partRailMetrics.width + 8,
                                        y: y + buttonTop),
                        cardWidth: cardWidth, margin: partRailMargin
                    ) {
                        ViewThatFits(in: .vertical) {
                            partSettings(partPanel).fixedSize(horizontal: false, vertical: true)
                            ScrollView { partSettings(partPanel) }
                        }
                    }
                    .allowsHitTesting(!dragging)
                    .animation(dragging && !reduceMotion ? .easeOut(duration: 0.18) : nil, value: cardOnLeft)
                    .animation(dockAnimation, value: dragging)
                }
                partToolRail(size: size, origin: origin, onRight: onRight)
                    .offset(x: x, y: y)
                    .animation(dockAnimation, value: dragging)
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
        }
    }

    private func partToolRail(size: CGSize, origin: CGPoint, onRight: Bool) -> some View {
        let foreground = AppTheme.label
        let shape = RoundedRectangle(cornerRadius: partRailMetrics.cornerRadius)
        return VStack(spacing: partRailMetrics.spacing) {
            partRailGrip
                .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("prepareViewport"))
                    .updating($partRailDrag) { value, state, _ in state = value }
                    .onEnded { value in
                        let dockRight = value.location.x >= size.width / 2 && canDockRailOnRight(in: size)
                        partRailDockRight = dockRight
                        partRailTop = railOrigin(in: size, onRight: dockRight,
                                                 top: origin.y + value.translation.height).y
                    })

            ForEach(PartInspectorPanel.allCases) { panel in
                Button {
                    NSApp.keyWindow?.focusViewport()
                    if workspace.tool.editsPart { workspace.confirmSupportEdits() }
                    partPanel = partPanel == panel ? nil : panel
                    if partPanel == .holes, enabledHoleTarget != nil { workspace.tool = .holes }
                } label: {
                    Image(panel.iconName)
                        .renderingMode(.template)
                        .resizable()
                        .frame(width: 16 + interfaceSize.extra, height: 16 + interfaceSize.extra)
                        .foregroundStyle(foreground)
                        .frame(width: partRailMetrics.buttonWidth, height: partRailMetrics.buttonHeight)
                }
                .buttonStyle(SurfaceButtonStyle(
                    background: partPanel == panel ? foreground.opacity(0.17) : .clear,
                    cornerRadius: 6, hoverBackground: foreground.opacity(0.24)))
                .help(panel.rawValue)
                .accessibilityLabel(panel.rawValue)
                .accessibilityAddTraits(partPanel == panel ? .isSelected : [])
            }
        }
        .padding(partRailMetrics.padding)
        .background(AppTheme.background, in: shape)
        .overlay { shape.strokeBorder(AppTheme.propertySeparator).allowsHitTesting(false) }
        .contextMenu {
            Button("Dock on Left") { partRailDockRight = false }.disabled(!onRight)
            Button("Dock on Right") { partRailDockRight = true }
                .disabled(onRight || !canDockRailOnRight(in: size))
        }
    }

    private var partRailGrip: some View {
        VStack(spacing: 2) {
            ForEach(0..<2) { _ in
                HStack(spacing: 2) {
                    ForEach(0..<3) { _ in Circle().frame(width: 2, height: 2) }
                }
            }
        }
        .foregroundStyle(AppTheme.label.opacity(0.55))
        .frame(width: partRailMetrics.buttonWidth, height: partRailGripHeight)
        .contentShape(Rectangle())
        .onHover { hovering in
            guard hovering != partRailGripHovered else { return }
            partRailGripHovered = hovering
            if hovering { NSCursor.openHand.push() } else { NSCursor.pop() }
        }
        .onDisappear {
            if partRailGripHovered {
                NSCursor.pop()
                partRailGripHovered = false
            }
        }
        .help("Drag to move the toolbar.")
        .accessibilityLabel("Move part toolbar")
    }

    @ViewBuilder private func partSettings(_ panel: PartInspectorPanel) -> some View {
        switch panel {
        case .supports:
            if workspace.selectedObjects.isEmpty {
                PrintSettingsCard { Text("Supports") } content: {
                    SupportToolPanel(workspace: workspace)
                }
            } else {
                SupportSettingsView(workspace: workspace)
            }
        case .hollow, .holes:
            PartStepsView(workspace: workspace, step: panel == .hollow ? .hollow : .holes).id(panel)
        }
    }

    private func preparationResult(_ summary: Workspace.PreparationSummary) -> some View {
        let partLabel = summary.reorientedParts == 1 ? "part" : "parts"
        let supportLabel = summary.supportCount == 1 ? "support" : "supports"
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Auto-prepare complete", systemImage: summary.reviewCount > 0 ? "exclamationmark.triangle" : "checkmark.circle")
                    .interfaceFont(12, weight: .semibold)
                    .foregroundStyle(summary.reviewCount > 0 ? AppTheme.warning : Color.green)
                Spacer()
                Button(action: workspace.dismissPreparationSummary) { Image(systemName: "xmark") }
                    .buttonStyle(.plain).accessibilityLabel("Dismiss preparation result")
            }
            Text("\(summary.reorientedParts) \(partLabel) reoriented · \(summary.supportCount) \(supportLabel)")
                .interfaceFont(12)
            if summary.reviewCount > 0 {
                Text(summary.reviewCount == 1 ? "1 check needs review" : "\(summary.reviewCount) checks need review")
                    .interfaceFont(11).foregroundStyle(.secondary)
                Button("Review issues") {
                    workspace.dismissPreparationSummary()
                    if let first = plateChecks.first { focus(first) }
                }
            }
        }
        .padding(12).frame(width: 300)
        .background(AppTheme.panelBackground, in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(AppTheme.propertySeparator) }
    }

    /// Space at both ends of the Prepare tool strip, and at the header's right end, so their buttons line up.
    private let toolbarEdgeInset: CGFloat = 12

    private var toolStrip: some View {
        HStack(spacing: 12) {
            HStack(spacing:2) {
                ForEach(TransformTool.allCases) { tool in
                    Button {
                        NSApp.keyWindow?.focusViewport()
                        workspace.tool = tool
                    } label: {
                        Image(systemName:tool.symbol).interfaceFont(13)
                            .frame(width: toolbarButtonWidth, height: toolbarButtonHeight)
                    }.buttonStyle(SurfaceButtonStyle(cornerRadius:6,selected:workspace.tool == tool && !workspace.transformHidden))
                        .help("\(tool.rawValue) (\(shortcuts.title(tool.shortcutAction))) · \(shortcuts.title(.cycleTool)) cycles tools")
                        .accessibilityLabel(tool.rawValue)
                        .accessibilityAddTraits(workspace.tool == tool && !workspace.transformHidden ? .isSelected : [])
                }
            }.padding(2).background(AppTheme.panelBackground,in:RoundedRectangle(cornerRadius:7))
            if workspace.tool.isTransform && !workspace.transformHidden && !workspace.selectedObjects.isEmpty {
                TransformToolbarInputs(workspace: workspace, tool: workspace.tool)
                    .frame(width: 284 + 16 * interfaceSize.extra, alignment: .leading)
            }
            if workspace.tool.isTransform && !workspace.transformHidden && !workspace.selectedObjects.isEmpty {
                GizmoAxesButton(local: workspace.gizmoLocal) { workspace.gizmoLocal.toggle() }
            }
            Spacer(minLength: 0)
            if !workspace.selection.isEmpty {
                HStack(spacing: 8) {
                    // Dimmed rather than hidden with one part selected, so the buttons don't shift.
                    stripButton(workspace.selectedObjects.count < 2 ? "Select 2 or more parts to arrange"
                                    : "Arrange the selected parts on the plate with support clearance. Other parts stay where they are.",
                                height: toolbarControlHeight, action: workspace.arrange) {
                        // This symbol fills its box more than its neighbours, so it's drawn 1.5 pt smaller to match them.
                        Image(systemName: "rectangle.3.group").interfaceFont(11.5)
                    }
                        .disabled(workspace.selectedObjects.count < 2)
                    stripButton("Center selection on plate",height:toolbarControlHeight,action:workspace.center) { CenterOnPlateIcon() }
                    stripButton("arrow.down.to.line","Drop each selected part to the plate",height:toolbarControlHeight,action:workspace.drop)
                }
                // Sets the selection tools apart from Auto-Prepare, which works on the whole plate.
                AppTheme.propertySeparator.frame(width: 1, height: toolbarButtonHeight)
            }
            autoPrepareButton

        }
        .disabled(workspace.busyMessage != nil)
        .padding(.horizontal, toolbarEdgeInset)
        .frame(height: prepareToolbarHeight)
    }

    private func stripButton(_ symbol: String, _ help: String, height: CGFloat? = nil, action: @escaping () -> Void) -> some View {
        stripButton(help, height: height, action: action) { Image(systemName: symbol) }
    }

    private func stripButton<Label: View>(
        _ help: String, accessibilityLabel: String? = nil, height: CGFloat? = nil, action: @escaping () -> Void,
        @ViewBuilder label: () -> Label
    ) -> some View {
        Button(action: action) {
            label()
                .interfaceFont(13)
                .modifier(DimmedWhenDisabled())
                .frame(width: height ?? toolbarButtonWidth, height: height ?? toolbarButtonHeight) // Square when given a height.
        }
        .buttonStyle(SurfaceButtonStyle(background: AppTheme.panelBackground, cornerRadius: 6))
        .help(help)
        .accessibilityLabel(accessibilityLabel ?? help)
    }
    /// Why the plate can't be sent as it is. The printer selector can't fix these, so Send only explains them.
    private var sendPlateProblem: String? {
        if workspace.showExternalPrint { return "Close the print file to send your plate." }
        if workspace.busyMessage != nil { return "Wait for the current operation to finish." }
        if workspace.visibleObjects.isEmpty { return "Add something to the plate to send it." }
        if let off = workspace.visibleObjects.first(where: { !Workspace.isOnPlate($0) }) { return "Move \(off.name) onto the plate first." }
        return nil
    }

    /// Orients, arranges and supports the plate. An icon at the tool strip's right end, like the other plate tools.
    private var autoPrepareButton: some View {
        stripButton("Auto-Prepare: choose orientations, arrange parts, and apply adaptive supports. Undo restores the previous plate.",
                    height: toolbarControlHeight, action: {
            preview.setCut(nil) // Same as Esc: the plate is about to change.
            NSApp.keyWindow?.focusViewport()
            workspace.autoPrepare()
        }) {
            // Bolder than its neighbours: the one whole-plate action.
            Image(systemName: "sparkles").interfaceFont(14, weight: .medium) // 1 pt over the toolbar's 13.
        }
        .accessibilityLabel("Auto-Prepare")
        .disabled(workspace.visibleObjects.isEmpty || workspace.busyMessage != nil)
    }

    private func beginRename(_ object: SceneObject) { renameDraft = object.name; renamingObject = object.id }
    private func finishRename(_ id: UUID) {
        guard renamingObject == id else { return }
        renamingObject = nil
        if workspace.folders.contains(where: { $0.id == id }) { workspace.renameFolder(id, to: renameDraft); return }
        workspace.rename(id,to: renameDraft)
    }
    /// Menu actions apply to the clicked row, which may not be what's selected.
    private func selecting(_ object: SceneObject, then action: () -> Void) {
        if !workspace.selection.contains(object.id) { workspace.selection = [object.id] }
        action()
    }
    @ViewBuilder private func objectMenu(_ object: SceneObject) -> some View {
        Button("Rename") { beginRename(object) }
        Button("Duplicate") { selecting(object) { workspace.duplicate() } }
        Button(object.isVisible ? "Hide" : "Show") { workspace.setVisible(!object.isVisible,object.id) }
        Divider()
        Button("Center on Plate") { selecting(object) { workspace.center() } }
        Button("Drop to Plate") { selecting(object) { workspace.drop() } }
        Divider()
        // Each turns on or off for the part right-clicked, and for the rest of the selection when it's part of one.
        let supported = object.supports?.enabled == true, hollow = object.adjustments.hollow?.enabled == true
        let holes = object.adjustments.holes?.enabled == true
        Button(supported ? "Remove Supports" : "Add Supports") {
            selecting(object) {
                if supported && workspace.tool == .supports { workspace.cancelSupportEdits() }
                workspace.setEditedSupportsEnabled(!supported)
                if !supported { workspace.supportsPanelRequest &+= 1 }
            }
        }.disabled(!object.isVisible)
        Button(hollow ? "Remove Hollow" : "Add Hollow") {
            selecting(object) {
                if hollow { workspace.editSelectedAdjustments { $0.hollow?.enabled = false } } else { workspace.addHollow() }
            }
        }.disabled(!object.isVisible)
        Button(holes ? "Remove Holes" : "Add Holes") {
            selecting(object) {
                if holes {
                    workspace.editSelectedAdjustments { $0.holes?.enabled = false }
                    if workspace.tool == .holes { workspace.confirmSupportEdits() }
                } else { workspace.addHoles() }
            }
        }.disabled(!object.isVisible)
        Divider()
        Button("Delete") { selecting(object) { workspace.deleteSelection() } }
    }
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("OBJECTS").font(.caption.bold()).tracking(1.5)
                Spacer()
            }.padding(.horizontal, 12).frame(height: prepareToolbarHeight)
            Color.clear.frame(height: 1)
            objectsList
            AppTheme.propertySeparator.frame(height: 1)
            // Hidden by default while active printers work. Re-enable without rebuilding via:
            // `defaults write com.robbietilton.Resinroom showPrinterDebugSwitcher -bool true`
            if UserDefaults.standard.bool(forKey: "showPrinterDebugSwitcher") {
                PrinterStateDebugSwitcher(model: printers.status, clearResin: workspace.clearResinForDebug)
                AppTheme.propertySeparator.frame(height: 1)
            }
            HStack(spacing: 8) {
                stripButton("folder.badge.plus", "New folder, holding the selected parts (\(shortcuts.title(.newFolder)))",
                            action: workspace.newFolder)
                    .disabled(!workspace.canMakeFolder || workspace.busyMessage != nil)
                stripButton("plus.square.on.square", "Duplicate selected into nearby free space (\(shortcuts.title(.duplicate)))",
                            action: workspace.duplicate)
                    .disabled(workspace.selection.isEmpty || workspace.busyMessage != nil)
                stripButton("Import a model (\(shortcuts.title(.importModel)))", accessibilityLabel: "Import model",
                            action: workspace.chooseImport) {
                    ImportTrayIcon().scaleEffect(0.83)
                }
                .disabled(workspace.busyMessage != nil)
                Spacer()
                stripButton("trash", "Delete selected (Delete / Backspace)", action: workspace.deleteSelection)
                    .disabled((workspace.selection.isEmpty && workspace.selectedFolders.isEmpty) || workspace.busyMessage != nil)
            }.padding(12)
        }
    }

    private var objectsList: some View {
        let partChecks = Dictionary(grouping: plateChecks.filter { $0.part != nil }) { $0.part! }
        return ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(listRows) { row in
                        Group {
                            switch row {
                            case .folder(let folder, let members): folderRow(folder, members: members)
                            case .part(let object, let folder):
                                objectRow(object, checks: partChecks[object.id] ?? []).padding(.leading, folder == nil ? 0 : 16)
                            }
                        }
                        .id(row.id)
                        .background(GeometryReader { geometry in
                            Color.clear.preference(key: ObjectRowFrames.self,
                                                   value: [row.id: geometry.frame(in: .named("objectsList"))])
                        })
                        .opacity(objectListDrag.map { !$0.copying && $0.dims(row) } == true ? 0.5 : 1)
                    }
                }
                .coordinateSpace(name: "objectsList")
                .onPreferenceChange(ObjectRowFrames.self) { objectRowFrames = $0 }
                // Where a dragged row would land; indented when it would go into a folder.
                .overlay(alignment: .topLeading) {
                    if let drag = objectListDrag {
                        Capsule().fill(AppTheme.label).frame(height: 2)
                            .padding(.leading, drag.indented ? 16 : 0)
                            .offset(y: drag.lineY - 1).allowsHitTesting(false)
                    }
                }
                .padding(10)
            }
            .onAppear(perform: watchModifiers)
            .onDisappear {
                if let modifierMonitor { NSEvent.removeMonitor(modifierMonitor) }; modifierMonitor = nil
                if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }; escapeMonitor = nil
                setCopyCursor(false)
            }
            .focusable()
            .focusEffectDisabled()
            .focused($objectListFocused)
            .onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { press in
                guard objectListFocused, !renameFocused, !workspace.objects.isEmpty else { return .ignored }
                let ids = workspace.objects.map(\.id)
                let direction = press.key == .upArrow ? -1 : 1
                let current = objectSelectionCursor.flatMap { workspace.selection.contains($0) ? ids.firstIndex(of: $0) : nil }
                    ?? ids.firstIndex(where: { workspace.selection.contains($0) })
                let index = current.map { min(ids.count - 1, max(0, $0 + direction)) }
                    ?? (direction == 1 ? 0 : ids.count - 1)
                selectObjectRow(ids[index], extendRange: press.modifiers.contains(.shift))
                scroll.scrollTo(ids[index])
                return .handled
            }
            .onKeyPress(keys: ["a"]) { press in
                guard objectListFocused, !renameFocused, press.modifiers == .command else { return .ignored }
                workspace.selection = Set(workspace.objects.map(\.id))
                return .handled
            }
        }
    }

    /// How many issues a part has: red if any is an error, amber otherwise. Hover lists them; each click goes to the
    /// next one, starting from the first.
    /// Width × depth × height as placed, in mm, compact for the row's right edge: "42×38×90".
    /// Its own size (not turned with it) in the interface's units, with the unit: "40×20×12 mm" or "1.575×0.787×0.472 in".
    static func sizeText(_ object: SceneObject, unit: InterfaceUnit) -> String {
        let size = object.unrotatedSize * unit.perMillimeter
        return [size.x, size.y, size.z].map { Double($0).formatted(.number.precision(.fractionLength(unit == .inches ? 0...3 : 0...1))) }
            .joined(separator: "×") + " " + unit.rawValue
    }
    /// "Supports", or a dimmed "No supports" so an unsupported part stands out when scanning. Off the plate says so.
    static func supportsText(_ object: SceneObject) -> Text {
        if !Workspace.isOnPlate(object) && object.isVisible { return Text(Workspace.isTooTall(object) ? "Too tall" : "Off the plate") }
        return object.supports?.enabled == true ? Text("Supports") : Text("No supports").foregroundStyle(.tertiary)
    }

    private func objectRow(_ object: SceneObject, checks: [PlateCheck]) -> some View {
        let selected = workspace.selection.contains(object.id)
        return HStack(spacing: 10) {
            ObjectVisibilityEye(workspace: workspace, object: object)
                .frame(width: 22, height: 24)
                // A press on the eye is the eye's alone: without this the row's click and drag (reorder) saw it too.
                .highPriorityGesture(DragGesture(minimumDistance: 0))
            VStack(alignment: .leading, spacing: 4) {
                if renamingObject == object.id {
                    TextField("Name", text: $renameDraft).textFieldStyle(.plain).focused($renameFocused)
                        .onAppear { renameFocused = true }
                        .onSubmit { finishRename(object.id) }
                        .onExitCommand { renamingObject = nil }
                        .onChange(of: renameFocused) { _, focused in if !focused { finishRename(object.id) } }
                } else {
                    HStack(spacing: 6) {
                        Text(object.name).lineLimit(1)
                        Spacer(minLength: 0)
                        if !checks.isEmpty { IssuePill(checks: checks, go: focus) }
                    }
                }
                // "Supports · 64×22×18 mm", the size dimmed; it's cut short at the end if the panel is narrow.
                (Self.supportsText(object) + Text(" · " + Self.sizeText(object, unit: unit)).foregroundStyle(.tertiary))
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading) // So the pill reaches the row's right edge.
            .opacity(object.isVisible ? 1 : 0.4) // Hidden: the whole row's text steps back, not just the name.
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 8)
        .background(selected ? AppTheme.objectSelection : .clear, in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
        // One tap handler, so a click selects straight away; a separate double-tap gesture would hold every
        // single click until the double-click time ran out. The event's click count spots the double-click.
        .onTapGesture {
            guard renamingObject != object.id else { return }
            let event = NSApp.currentEvent
            if (event?.clickCount ?? 1) >= 2 {
                selectObjectRow(object.id)
                beginRename(object)
                return
            }
            let modifiers = event?.modifierFlags ?? []
            objectListFocused = true
            selectObjectRow(object.id, extendRange: modifiers.contains(.shift), toggle: modifiers.contains(.command))
        }
        .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("objectsList"))
            .onChanged { drag in
                guard renamingObject == nil, workspace.busyMessage == nil else { return }
                if objectListDrag == nil {
                    // A selected row brings the rest of the selection along; another row is selected and dragged alone.
                    if !workspace.selection.contains(object.id) { selectObjectRow(object.id) }
                    let ids = workspace.objects.map(\.id).filter { workspace.selection.contains($0) }
                    objectListDrag = ObjectListDrag(ids: ids)
                }
                dragMoved(to: drag.location)
            }
            .onEnded { _ in dragEnded() })
        .onHover { inside in
            if inside { hoveredObjectRow = object.id } else if hoveredObjectRow == object.id { hoveredObjectRow = nil }
            updateCopyCursor()
        }
        .contextMenu { objectMenu(object) }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityAction(named: "Select") { selectObjectRow(object.id) }
    }

    /// The list as shown: the top-level items in order, each folder's line followed by its parts unless it's collapsed.
    private var listRows: [ObjectListRow] {
        let folders = Dictionary(uniqueKeysWithValues: workspace.folders.map { ($0.id, $0) })
        let members = Dictionary(grouping: workspace.objects.filter { $0.folder != nil }) { $0.folder! }
        let parts = Dictionary(workspace.objects.map { ($0.id, $0) }) { first, _ in first }
        var rows: [ObjectListRow] = []
        for id in workspace.listOrder {
            if let folder = folders[id] {
                rows.append(.folder(folder, members[id] ?? []))
                if !folder.isCollapsed { rows += (members[id] ?? []).map { .part($0, folder: id) } }
            } else if let part = parts[id] {
                rows.append(.part(part, folder: nil))
            }
        }
        return rows
    }
    private func dragMoved(to location: CGPoint) {
        guard let drag = objectListDrag else { return }
        let target = dropTarget(at: location, wholeFolder: drag.wholeFolder)
        objectListDrag?.place = target.place; objectListDrag?.lineY = target.lineY
        if case .inFolder = target.place { objectListDrag?.indented = true } else { objectListDrag?.indented = false }
        objectListDrag?.copying = NSEvent.modifierFlags.contains(.option)
        updateCopyCursor()
    }
    private func dragEnded() {
        guard let drag = objectListDrag else { return }
        objectListDrag = nil
        workspace.moveInList(drag.ids, to: drag.place, copying: NSEvent.modifierFlags.contains(.option), wholeFolder: drag.wholeFolder)
        updateCopyCursor()
    }
    /// Where a drag at `location` would land, and where to draw the line. Just under an open folder's line or between its
    /// parts goes into the folder; just under its last part (or under an empty open folder), it goes in when the pointer
    /// is over the indented parts and stays out otherwise. A whole folder never goes into another, so a drop inside one
    /// lands just above it.
    private func dropTarget(at location: CGPoint, wholeFolder: UUID?) -> (place: ObjectList.Place, lineY: CGFloat) {
        let rows = listRows
        func top(_ row: ObjectListRow) -> CGFloat { (objectRowFrames[row.id]?.minY ?? 0) - 1.5 }
        let k = rows.firstIndex { objectRowFrames[$0.id].map { location.y < $0.midY } ?? false } ?? rows.count
        let above = k > 0 ? rows[k - 1] : nil, below = k < rows.count ? rows[k] : nil
        let end = (above.flatMap { objectRowFrames[$0.id]?.maxY } ?? 0) + 1.5
        let indented = location.x > 30
        // At the top level, just before `row`: a folder's own line stands for the folder; a part in a folder can't
        // be reached here (that's inside), so it means before its folder.
        func outsideBefore(_ row: ObjectListRow?) -> (ObjectList.Place, CGFloat) {
            switch row {
            case .folder(let folder, _): return (.top(before: folder.id), top(row!))
            case .part(let object, nil): return (.top(before: object.id), top(row!))
            case .part(_, let folder?):
                let header = rows.first { $0.id == folder }
                return (.top(before: folder), header.map(top) ?? top(row!))
            case nil: return (.top(before: nil), end)
            }
        }
        if wholeFolder != nil { return outsideBefore(below) }
        switch above {
        case .folder(let folder, let members) where !folder.isCollapsed:
            if !members.isEmpty, case .part(let next, _) = below { return (.inFolder(folder.id, before: next.id), top(below!)) }
            // An empty folder: in it when over the indent.
            return indented ? (.inFolder(folder.id, before: nil), end) : outsideBefore(below)
        case .part(_, let folder?):
            if case .part(let next, let same) = below, same == folder { return (.inFolder(folder, before: next.id), top(below!)) }
            return indented ? (.inFolder(folder, before: nil), end) : outsideBefore(below)
        default:
            return outsideBefore(below)
        }
    }
    /// Option over a row (or Option while dragging) shows the copy cursor, so you can see a drag will duplicate.
    /// Esc leaves the layer view wherever the focus is in the workspace window, e.g. after picking a part in the list.
    private func watchModifiers() {
        if escapeMonitor == nil {
            escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                guard event.keyCode == 53, event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.function).isEmpty,
                      layerCut, !viewingFile, let window = event.window, window.attachedSheet == nil,
                      // The 3D view has its own Esc (it cancels a support edit first); a text field's Esc cancels typing.
                      !(window.firstResponder is ViewportView), !(window.firstResponder is NSText),
                      Self.containsViewport(window.contentView) else { return event }
                preview.setCut(nil)
                return nil
            }
        }
        guard modifierMonitor == nil else { return }
        modifierMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
            if objectListDrag != nil { objectListDrag?.copying = event.modifierFlags.contains(.option) }
            updateCopyCursor(event.modifierFlags)
            return event
        }
    }
    private static func containsViewport(_ view: NSView?) -> Bool {
        guard let view else { return false }
        return view is ViewportView || view.subviews.contains { containsViewport($0) }
    }
    private func updateCopyCursor(_ flags: NSEvent.ModifierFlags = NSEvent.modifierFlags) {
        setCopyCursor(flags.contains(.option) && (hoveredObjectRow != nil || objectListDrag != nil) && renamingObject == nil)
    }
    private func setCopyCursor(_ shown: Bool) {
        guard shown != copyCursorShown else { return }
        copyCursorShown = shown
        if shown { NSCursor.dragCopy.push() } else { NSCursor.pop() }
    }

    /// A folder's line: its eye (all its parts), the arrow that collapses it, its name and how many parts it holds.
    /// A click selects its parts; a double-click renames it; it drags (and Option-drags to copy) as a whole.
    private func folderRow(_ folder: ObjectFolder, members: [SceneObject]) -> some View {
        let ids = members.map(\.id)
        let selected = workspace.selectedFolders.contains(folder.id)
        let visible = folder.isVisible
        return HStack(spacing: 6) {
            Button { workspace.toggleFolderVisible(folder.id) } label: {
                Image(systemName: visible ? "eye" : "eye.slash").interfaceFont(12)
                    .foregroundStyle(visible ? AppTheme.label : AppTheme.secondaryLabel)
                    .frame(width: 22, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(visible ? "Hide the parts in this folder" : "Show the parts in this folder")
            .padding(.trailing, 4)
            Button { workspace.toggleFolderCollapsed(folder.id) } label: {
                Image(systemName: "chevron.right").interfaceFont(9, weight: .semibold)
                    .rotationEffect(.degrees(folder.isCollapsed ? 0 : 90))
                    .foregroundStyle(AppTheme.secondaryLabel)
                    .frame(width: 12, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(folder.isCollapsed ? "Show the parts" : "Hide the parts from the list")
            Image(systemName: "folder").foregroundStyle(AppTheme.secondaryLabel)
            if renamingObject == folder.id {
                TextField("Name", text: $renameDraft).textFieldStyle(.plain).focused($renameFocused)
                    .onAppear { renameFocused = true }
                    .onSubmit { finishRename(folder.id) }
                    .onExitCommand { renamingObject = nil }
                    .onChange(of: renameFocused) { _, focused in if !focused { finishRename(folder.id) } }
            } else {
                Text(folder.name).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .opacity(visible ? 1 : 0.4)
        .padding(.vertical, 8)
        .padding(.horizontal, 8)
        .background(selected ? AppTheme.objectSelection : .clear, in: RoundedRectangle(cornerRadius: 7))
        .contentShape(Rectangle())
        .onTapGesture {
            guard renamingObject != folder.id else { return }
            let event = NSApp.currentEvent
            if (event?.clickCount ?? 1) >= 2 { renameDraft = folder.name; renamingObject = folder.id; return }
            let modifiers = event?.modifierFlags ?? []
            objectListFocused = true
            if modifiers.contains(.command) && selected {
                workspace.deselectFolder(folder.id)
            } else {
                workspace.selectFolders([folder.id], adding: modifiers.contains(.command) || modifiers.contains(.shift))
            }
            objectSelectionAnchor = ids.first; objectSelectionCursor = ids.last
        }
        .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("objectsList"))
            .onChanged { drag in
                guard renamingObject == nil, workspace.busyMessage == nil else { return }
                if objectListDrag == nil {
                    workspace.selectFolders([folder.id])
                    objectListDrag = ObjectListDrag(ids: ids, wholeFolder: folder.id)
                }
                dragMoved(to: drag.location)
            }
            .onEnded { _ in dragEnded() })
        .onHover { inside in
            if inside { hoveredObjectRow = folder.id } else if hoveredObjectRow == folder.id { hoveredObjectRow = nil }
            updateCopyCursor()
        }
        .contextMenu {
            Button("Rename") { renameDraft = folder.name; renamingObject = folder.id }
            Button("Remove Folder") { workspace.removeFolder(folder.id) }
            Divider()
            Button("Delete Folder and Its Parts") { workspace.deleteFolders([folder.id]) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Folder \(folder.name)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func selectObjectRow(_ id: UUID, extendRange: Bool = false, toggle: Bool = false) {
        if extendRange {
            let ids = workspace.objects.map(\.id)
            let anchor = objectSelectionAnchor.flatMap { workspace.selection.contains($0) ? $0 : nil }
                ?? ids.first(where: { workspace.selection.contains($0) }) ?? id
            if let start = ids.firstIndex(of: anchor), let end = ids.firstIndex(of: id) {
                workspace.selection = Set(ids[min(start, end)...max(start, end)])
                objectSelectionAnchor = anchor
                objectSelectionCursor = id
                return
            }
        }
        if toggle {
            if workspace.selection.contains(id) { workspace.selection.remove(id) }
            else { workspace.selection.insert(id) }
        } else {
            workspace.selection = [id]
        }
        objectSelectionAnchor = id
        objectSelectionCursor = id
    }

}

/// One line of the objects list: a folder, or a part (and the folder it's shown in).
private enum ObjectListRow: Identifiable {
    case folder(ObjectFolder, [SceneObject])
    case part(SceneObject, folder: UUID?)
    var id: UUID { switch self { case .folder(let folder, _): folder.id; case .part(let object, _): object.id } }
}
/// The rows being dragged in the objects list, where they'd land, and whether they'd be copied (Option held).
private struct ObjectListDrag {
    var ids: [UUID]
    /// Set when a folder's line is dragged: the folder moves (or is copied) as a whole.
    var wholeFolder: UUID? = nil
    var place = ObjectList.Place.top(before: nil)
    var copying = false
    var lineY: CGFloat = 0
    var indented = false
    /// Faded while moving: the dragged parts, or the dragged folder's line.
    func dims(_ row: ObjectListRow) -> Bool {
        switch row {
        case .folder(let folder, _): folder.id == wholeFolder
        case .part(let object, _): ids.contains(object.id)
        }
    }
}
private struct ObjectRowFrames: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) { value.merge(nextValue()) { $1 } }
}

/// An open section's content, lined up with its heading's text (Advanced settings, Edit Supports) so it reads as
/// inside it.
private struct InsetSection: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(.horizontal, 4).frame(maxWidth: .infinity, alignment: .leading)
    }
}
/// A small grey label for a group inside a section ("TOOLS", "VIEW").
private struct SectionLabel: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title.uppercased()).interfaceFont(10, weight: .medium).tracking(0.6).foregroundStyle(AppTheme.secondaryLabel)
    }
}

private struct ImportTrayIcon: View {
    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 6, y: 4))
            path.addLine(to: CGPoint(x: 3, y: 4))
            path.addQuadCurve(to: CGPoint(x: 1, y: 6), control: CGPoint(x: 1, y: 4))
            path.addLine(to: CGPoint(x: 1, y: 14))
            path.addQuadCurve(to: CGPoint(x: 3, y: 16), control: CGPoint(x: 1, y: 16))
            path.addLine(to: CGPoint(x: 15, y: 16))
            path.addQuadCurve(to: CGPoint(x: 17, y: 14), control: CGPoint(x: 17, y: 16))
            path.addLine(to: CGPoint(x: 17, y: 6))
            path.addQuadCurve(to: CGPoint(x: 15, y: 4), control: CGPoint(x: 17, y: 4))
            path.addLine(to: CGPoint(x: 12, y: 4))

            path.move(to: CGPoint(x: 9, y: 2))
            path.addLine(to: CGPoint(x: 9, y: 12.5))
            path.move(to: CGPoint(x: 5.5, y: 9))
            path.addLine(to: CGPoint(x: 9, y: 12.5))
            path.addLine(to: CGPoint(x: 12.5, y: 9))
        }
        .stroke(style: StrokeStyle(lineWidth: 1.65, lineCap: .round, lineJoin: .round))
        .frame(width: 18, height: 18)
    }
}

private struct PartCardLayout: Layout {
    let viewport: CGSize
    var origin: CGPoint
    let cardWidth: CGFloat
    let margin: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(origin.x, origin.y) }
        set { origin = CGPoint(x: newValue.first, y: newValue.second) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        viewport
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let card = subviews.first else { return }
        let available = ProposedViewSize(width: cardWidth, height: max(1, bounds.height - 2 * margin))
        let height = card.sizeThatFits(available).height
        let top = max(margin, min(origin.y, bounds.height - height - margin))
        let left = max(margin, min(origin.x, bounds.width - cardWidth - margin))
        card.place(at: CGPoint(x: bounds.minX + left, y: bounds.minY + top),
                   anchor: .topLeading, proposal: available)
    }
}

struct PreparationCountdown: ViewModifier {
    let duration: Double
    let onExpire: () -> Void
    @State private var remaining = 1.0

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                GeometryReader { geometry in
                    Rectangle()
                        .fill(Color.primary.opacity(0.32))
                        .frame(width: geometry.size.width * remaining)
                }
                .frame(height: 2)
                .clipShape(RoundedRectangle(cornerRadius: 1))
                .padding(.horizontal, 7)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .task {
                withAnimation(.linear(duration: duration)) { remaining = 0 }
                do {
                    try await Task.sleep(for: .seconds(duration))
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.2), onExpire)
            }
    }
}

private enum PartInspectorPanel: String, CaseIterable, Identifiable {
    case supports = "Supports"
    case hollow = "Hollow"
    case holes = "Holes"

    var id: Self { self }

    var iconName: String {
        switch self {
        case .supports: "PartSupports"
        case .hollow: "PartHollow"
        case .holes: "PartHoles"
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
                .interfaceFont(13, weight: .semibold)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 2)
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
        }
        .background(AppTheme.panelBackground.opacity(0.9), in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(AppTheme.propertySeparator)
                .allowsHitTesting(false)
        }
    }
}

/// Contextual key legend; intentionally noninteractive so it never intercepts transforms.
private struct TransformKeyGuide: View {
    let tool: TransformTool
    let instant: Bool
    /// The gizmo's axes, shown under the tool with the key that flips them (as the toolbar's axes switch does).
    let local: Bool
    @ObservedObject private var shortcuts = ShortcutSettings.shared
    var body: some View {
        VStack(alignment:.leading,spacing:5) {
            if instant {
                hint(["X","Y","Z"],"One axis")
                if tool != .rotate { hint(["⇧X/Y/Z"],"Other two axes") }
                hint(["⇧"],"Hold for fine control")
                if let binding = shortcuts.binding(tool.shortcutAction) {
                    hint([binding.display],tool == .scale ? "Uniform" : "Screen space")
                }
                hint(["0–9"],"Value")
                hint(["↵"],"Confirm")
                hint(["Esc"],"Cancel")
            } else {
                if let binding = shortcuts.binding(tool.shortcutAction) { hint([binding.display],tool.rawValue) }
                if let binding = shortcuts.binding(.gizmoAxes) { hint([binding.display],local ? "Switch to global" : "Switch to local") }
            }
        }.interfaceFont(11).foregroundStyle(.secondary).lineLimit(1).fixedSize()
    }
    private func hint(_ keys: [String],_ title: String) -> some View {
        KeyHint(keys: keys, title: title, keyColumn: instant ? 54 : nil)
    }
}

/// Key caps share one column width, so the labels line up down the stack.
private struct KeyHint: View {
    let keys: [String]
    let title: String
    var keyColumn: CGFloat?
    var body: some View {
        HStack(spacing:8) {
            HStack(spacing:3) {
                ForEach(Array(keys.enumerated()),id:\.offset) { _,key in
                    Text(key).font(.system(size:10,weight:.medium,design:.monospaced))
                        .padding(.horizontal,4).frame(minWidth:16,minHeight:16)
                        .background(Color.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:4))
                }
            }.frame(minWidth:keyColumn,alignment:.leading)
            Text(title)
        }
    }
}

/// Which layer the model is cut at, and the keys that work there. Layers count from 1.
private struct LayerKeyGuide: View {
    let layer: Int
    let count: Int
    let closesFile: Bool
    let hasIssues: Bool
    let marksHidden: Bool
    let onIssueLayer: Bool
    @ObservedObject private var shortcuts = ShortcutSettings.shared
    private let keyColumn: CGFloat = 58
    var body: some View {
        VStack(alignment:.leading,spacing:5) {
            Text("Layer \((layer + 1).formatted()) / \(count.formatted())").monospacedDigit()
            let keys = [shortcuts.binding(.nextLayer), shortcuts.binding(.previousLayer)].compactMap { $0?.display }
            if !keys.isEmpty { KeyHint(keys: keys, title: "Step layers", keyColumn: keyColumn) }
            let issueKeys = [shortcuts.binding(.nextIssue), shortcuts.binding(.previousIssue)].compactMap { $0?.display }
            if hasIssues, !issueKeys.isEmpty { KeyHint(keys: issueKeys, title: "Jump to issue", keyColumn: keyColumn) }
            if hasIssues, onIssueLayer || marksHidden, let key = shortcuts.binding(.toggleIssueMarks)?.display {
                KeyHint(keys: [key], title: marksHidden ? "Show marks" : "Hide marks", keyColumn: keyColumn)
            }
            KeyHint(keys: ["Esc"], title: closesFile ? "Close file" : "Exit layer view", keyColumn: keyColumn)
        }.interfaceFont(11).foregroundStyle(.secondary).lineLimit(1).fixedSize()
    }
}

/// Takes the popover's initial focus, so opening it to read doesn't select the text in its first field. Clicking the field still edits it.
private struct PopoverFocusHolder: NSViewRepresentable {
    final class Holder: NSView {
        override var acceptsFirstResponder: Bool { true }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.initialFirstResponder = self
            DispatchQueue.main.async { [weak self, weak window] in // In case SwiftUI has already focused the field.
                guard let self, let window, self.window === window else { return }
                window.makeFirstResponder(self)
            }
        }
    }
    func makeNSView(context: Context) -> Holder { Holder() }
    func updateNSView(_ view: Holder, context: Context) {}
}

/// Cancel and OK for the tools that edit a part by clicking it, on Esc and Return.
private struct EditToolConfirmation: View {
    @ObservedObject var workspace: Workspace
    /// The tool's reset (clear the holes, or the custom support edits), beside Cancel: both undo, OK keeps.
    let clearLabel: String
    let canClear: Bool
    let clear: () -> Void
    var body: some View {
        HStack(spacing:6) {
            DialogActionButton(title: "Cancel", kind: .plain, action: workspace.cancelSupportEdits)
                .keyboardShortcut(.cancelAction).help("Undo the changes made since opening this tool (Esc)")
            ClearButton(label: clearLabel, action: clear).disabled(!canClear)
            Spacer()
            DialogActionButton(title: "OK", kind: .primary, action: workspace.confirmSupportEdits)
                .keyboardShortcut(.defaultAction).help("Keep these changes (Return)")
        }
    }
}

/// The app's own dialog buttons: the light main action, solid grey for a second choice, and plain text for Cancel or a
/// destructive action.
struct DialogActionButton: View {
    /// `quiet`: text only at rest, a grey fill on hover (beside a destructive button, like Edit… next to Remove…).
    enum Kind { case primary, secondary, plain, quiet, destructive }
    let title: String
    var kind = Kind.secondary
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
        let primary = kind == .primary, flat = kind == .plain || kind == .quiet || kind == .destructive, destructive = kind == .destructive
        Button(action: action) {
            Text(title).interfaceFont(12.5, weight: primary ? .medium : nil)
                .foregroundStyle(primary ? AppTheme.primaryLabel : destructive ? (hovering && isEnabled ? Color.white : Color.red) : AppTheme.label)
                .padding(.horizontal, 13).frame(height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(SurfaceButtonStyle(background: flat ? .clear : AppTheme.secondaryActionFill, cornerRadius: 9, selected: primary,
                                        hoverBackground: destructive ? AppTheme.destructiveHover : kind == .plain ? AppTheme.quietButtonOutline : AppTheme.secondaryActionHover,
                                        primary: primary))
        // Cancel is a faint outline at rest, so it reads as a button and stays inside the content edge. Hovering fills it.
        .overlay {
            if kind == .plain {
                RoundedRectangle(cornerRadius: 9,style: .continuous).strokeBorder(AppTheme.quietButtonOutline,lineWidth: 1).allowsHitTesting(false)
            }
        }
        .onHover { hovering = $0 }
        .opacity(isEnabled ? 1 : 0.4)
    }
}

/// Hollowing and holes share the inspector slot beside the part tool rail.
private struct PartStepsView: View {
    @ObservedObject var workspace: Workspace
    let step: Workspace.PartStep

    private var title: String { step == .hollow ? "Hollow" : "Holes" }

    /// Like Supports: the part's name, or how many are selected.
    private var selectionTitle: String? {
        let selected = workspace.selectedObjects
        return selected.isEmpty ? nil : selected.count == 1 ? selected[0].name : "\(selected.count) objects selected"
    }

    var body: some View {
        let parts = workspace.selectedObjects
        PrintSettingsCard {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                    if let selectionTitle {
                        Text(selectionTitle).interfaceFont(10, weight: .regular).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                stepToggle(parts.first)
            }
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                if !parts.isEmpty {
                    switch step {
                    case .hollow:
                        hollowSettings(parts)
                    case .holes:
                        holeSettings(parts)
                    }
                } else {
                    Text("Select an object to edit this step.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func stepToggle(_ part: SceneObject?) -> some View {
        Toggle(title, isOn: Binding(get: {
            switch step {
            case .hollow: part?.adjustments.hollow?.enabled == true
            case .holes: part?.adjustments.holes?.enabled == true
            }
        }, set: { enabled in
            guard let part else { return }
            if enabled {
                switch step {
                case .hollow: workspace.addHollow()
                case .holes: workspace.addHoles()
                }
            } else {
                workspace.editSelectedAdjustments { adjustments in
                    switch step {
                    case .hollow: adjustments.hollow?.enabled = false
                    case .holes: adjustments.holes?.enabled = false
                    }
                }
                if step == .holes, workspace.tool == .holes { workspace.confirmSupportEdits() }
            }
        }))
        .labelsHidden()
        .toggleStyle(NeutralSwitchStyle())
        .controlSize(.mini)
        .disabled(part == nil)
    }

    private func hollowSettings(_ parts: [SceneObject]) -> some View {
        let hollowed = parts.filter { $0.adjustments.hollow?.enabled == true }
        let walls = hollowed.map { $0.adjustments.hollow?.wall ?? PartAdjustments.Hollow().wall }
        let wall = walls.first ?? parts.first?.adjustments.hollow?.wall ?? PartAdjustments.Hollow().wall
        let mixed = Set(walls).count > 1
        return VStack(alignment: .leading, spacing: 8) {
            // Dragging shows the new wall straight away and hollows the parts once, on release. Mixed walls show
            // "Mixed" until changed; then every selected part gets the new wall.
            HStack {
                Text("Wall thickness")
                Spacer(minLength: 12)
                DragNumberField(value: Binding(get: { Double(wall) }, set: { value in
                    guard value > 0 else { return }
                    workspace.editSelectedAdjustments { $0.hollow?.wall = Float(value) }
                }), label: "Wall thickness", unit: "mm", mixed: mixed, range: 1...6, step: 0.5)
            }
            .opacity(hollowed.isEmpty ? DimWhenDisabled.faded : 1)
            .disabled(hollowed.isEmpty)
            if hollowed.contains(where: \.hollowIsPending) || workspace.hollowCalculating && !hollowed.isEmpty {
                Text("Calculating…").interfaceFont(11).foregroundStyle(.secondary)
            } else if hollowed.contains(where: { $0.resolvedShell?.mesh == nil }) {
                Text("Too thin to hollow at this wall.").interfaceFont(11).foregroundStyle(AppTheme.warning)
            }
        }
    }

    private func holeSettings(_ parts: [SceneObject]) -> some View {
        let enabled = parts.contains { $0.adjustments.holes?.enabled == true }
        let holes = parts.reduce(0) { $0 + ($1.adjustments.holes?.items.count ?? 0) }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Hole diameter")
                Spacer(minLength: 12)
                DragNumberField(value: Binding(get: { Double(workspace.holeDiameter) }, set: { value in
                    if value > 0 { workspace.holeDiameter = Float(value) }
                }), label: "Hole diameter", unit: "mm", range: 1...10, step: 0.5, width: 78)
            }
            .opacity(enabled ? 1 : DimWhenDisabled.faded)
            .disabled(!enabled)
            if enabled, workspace.tool == .holes {
                EditToolConfirmation(workspace: workspace, clearLabel: holes == 1 ? "Clear 1 hole" : "Clear \(holes) holes",
                                     canClear: holes > 0) {
                    workspace.editSelectedAdjustments { $0.holes?.items.removeAll() }
                }
            }
        }
    }
}

/// Clears a part's holes, or its support edits, beside Cancel in the tool's Cancel/OK row. Always in its place: faint
/// when there's nothing to clear, red on hover when there is. Cancel brings back what was cleared.
private struct ClearButton: View {
    let label: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false
    var body: some View {
        let hot = hovering && isEnabled
        Button(action: action) {
            ResetGlyph()
                .frame(width: 14, height: 14)
                .frame(width: 28, height: 28)
                .foregroundStyle(hot ? Color.white : AppTheme.label)
                .opacity(isEnabled ? 1 : 0.22)
                .background(hot ? AppTheme.destructiveHover : Color.clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(hot ? AppTheme.destructiveHover : AppTheme.quietButtonOutline, lineWidth: 1)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}
/// A row of choices on one track, the chosen one raised (like the Interface size control in Settings).
private struct SegmentTrack: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(2).background(AppTheme.controlBackground, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}
private struct TrackSegmentStyle: ButtonStyle {
    let selected: Bool
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(selected ? AppTheme.label : AppTheme.secondaryLabel)
            .frame(maxWidth: .infinity, minHeight: 28)
            .background(selected ? AppTheme.controlSelection : hovering || configuration.isPressed ? AppTheme.controlPressed : .clear,
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}

/// Resin applies to the whole plate, so it sits beside the printer rather than with a part's settings.
struct HeaderMaterialControl: View {
    @ObservedObject var workspace: Workspace
    @Environment(\.interfaceSize) private var interfaceSize
    @State private var isOpen = false
    @State private var showingDetails = false
    @State private var query = ""
    @State private var hovered = false
    /// The resin row under the pointer: while it's another row, the chosen one drops its fill (one fill at a time).
    @State private var hoveredRow: String?
    @FocusState private var searchFocused: Bool
    /// Opens the custom resin editor (nil resin: a new one).
    struct EditRequest: Identifiable { let id = UUID(); let resin: MaterialProfile? }
    @State private var editing: EditRequest?

    private var savedMaterial: MaterialProfile? {
        guard let selected = workspace.material,
              !workspace.materials.contains(where: { $0.id == selected.id }) else { return nil }
        return selected
    }

    private var matches: [MaterialProfile] {
        let profiles = (savedMaterial.map { [$0] } ?? []) + workspace.materials
        let terms = query.split(whereSeparator: \.isWhitespace)
        return profiles.filter { profile in
            terms.allSatisfy { profile.label.localizedStandardContains(String($0)) }
        }
    }

    var body: some View {
        Button {
            query = ""
            showingDetails = false
            isOpen.toggle()
        } label: {
            // Yellow without a resin, because a template file's settings are used. Chosen, it matches the printer selector.
            let missing = workspace.material == nil
            HStack(spacing: 5) {
                Image(systemName: "drop").interfaceFont(12)
                Text(workspace.material?.label ?? "Choose resin")
                    .interfaceFont(13).lineLimit(1).truncationMode(.tail)
                Image(systemName: "chevron.down").interfaceFont(9, weight: .semibold)
            }
            .foregroundStyle(missing ? AppTheme.warning : AppTheme.label)
            // Same height and corners as the printer selector and Send, so the header reads as one row of controls.
            .padding(.horizontal, 14)
            .frame(height: HeaderControlMetrics.height + 2 * interfaceSize.extra)
            .background(missing ? AppTheme.warning.opacity(0.12) : Color.primary.opacity(hovered || isOpen ? 0.08 : 0),
                        in: RoundedRectangle(cornerRadius: HeaderControlMetrics.cornerRadius, style: .continuous))
            // Wider in step with the name's text at larger interface sizes, so as much of the name still fits.
            .frame(maxWidth: 256 * (13 + interfaceSize.extra) / 13, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .fixedSize(horizontal: false, vertical: true)
        .help(workspace.material == nil ? "No resin chosen, so the printer’s default layer and exposure settings are used. Choose a resin."
                                          : "Resin for this plate")
        .disabled(workspace.busyMessage != nil)
        .onChange(of: workspace.resinPickerRequest) { _, _ in query = ""; showingDetails = false; isOpen = true }
        .sheet(item: $editing) { request in CustomResinSheet(workspace: workspace, editing: request.resin) }
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            Group {
                if showingDetails { materialDetails }
                else { materialPicker }
            }
            .background(AppTheme.panelBackground)
        }
    }

    private var materialPicker: some View {
        let results = matches
        let rowHeight = 29 + 2 * interfaceSize.extra
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search materials", text: $query)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .onSubmit {
                        if let first = results.first, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            select(first)
                        }
                    }
                if !query.isEmpty {
                    Button { query = ""; searchFocused = true } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                }
            }
            .interfaceFont(13)
            .padding(8)
            .background(AppTheme.panelInputBackground, in: RoundedRectangle(cornerRadius: 6))
            .padding(8)
            AppTheme.propertySeparator.frame(height: 1)
            if results.isEmpty {
                Text(workspace.isLoadingMaterials ? "Loading materials…"
                     : (query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? workspace.materialLibraryError ?? "No materials available"
                        : "No matching materials"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(results) { profile in
                            let selected = profile.id == workspace.material?.id
                            HStack(spacing: 2) {
                                Button { select(profile) } label: {
                                    HStack(spacing: 8) {
                                        Text(profile.label + (profile.id == savedMaterial?.id ? " (saved)" : ""))
                                        Spacer(minLength: 0)
                                        if selected { Image(systemName: "checkmark") }
                                    }
                                    .lineLimit(1)
                                    .padding(.horizontal, 8)
                                    .frame(height: rowHeight)
                                }
                                .buttonStyle(SurfaceButtonStyle(cornerRadius: 5, selected: selected && (hoveredRow == nil || hoveredRow == profile.id),
                                                                quietSelection: true))
                                .accessibilityAddTraits(selected ? .isSelected : [])
                                if profile.isCustom && profile.id != savedMaterial?.id {
                                    Button { isOpen = false; editing = EditRequest(resin: profile) } label: {
                                        Image(systemName: "pencil").frame(width: rowHeight, height: rowHeight)
                                    }
                                    .buttonStyle(SurfaceButtonStyle(cornerRadius: 5))
                                    .help("Edit this resin")
                                }
                            }
                            .onHover { inside in
                                if inside { hoveredRow = profile.id } else if hoveredRow == profile.id { hoveredRow = nil }
                            }
                        }
                    }
                    .padding(4)
                }
                .frame(height: min(280, CGFloat(results.count) * rowHeight + 8))
            }
            AppTheme.propertySeparator.frame(height: 1)
            // Quiet like the rows above: grey text, filling on hover (system bordered buttons in a popover don't
            // react to hover and look inactive).
            HStack {
                Button { isOpen = false; editing = EditRequest(resin: nil) } label: { Text("New Custom Resin…").padding(.horizontal, 10).frame(height: 26) }
                Spacer()
                if workspace.material != nil {
                    Button { showingDetails = true } label: { Text("Material Details…").padding(.horizontal, 10).frame(height: 26) }
                }
            }
            .buttonStyle(MenuFooterButtonStyle())
            .padding(8)
        }
        .interfaceFont(12)
        .frame(width: 350)
        .task { searchFocused = true }
    }

    private func select(_ profile: MaterialProfile) {
        workspace.selectMaterial(profile.id)
        isOpen = false
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack { Text(label); Spacer(minLength: 12); Text(value).foregroundStyle(.secondary).monospacedDigit() }
    }

    private var materialDetails: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { showingDetails = false } label: { Label("Materials", systemImage: "chevron.left") }
            if let profile = workspace.material {
                // The resin and its variant, then its settings with the values in a right-hand column.
                Text(profile.label).interfaceFont(13, weight: .semibold).padding(.bottom, 4)
                detailRow("Layer height", "\(profile.layerHeight.formatted()) mm")
                detailRow("Normal exposure", "\(profile.exposure.formatted()) s")
                detailRow("Bottom exposure", "\(profile.bottomExposure.formatted()) s")
                detailRow("Bottom layers", "\(profile.bottomLayers)")
                if profile.transitionLayers > 0 { detailRow("Transition layers", "\(profile.transitionLayers)") }
                if !profile.film.isEmpty {
                    detailRow("Temperature", "\(profile.temperature.formatted()) °C")
                    detailRow("Film", profile.film)
                }
            }
        }
        .interfaceFont(12)
        .padding(14)
        .frame(width: 350, alignment: .leading)
    }
}

/// A support (tip, pillar, foot) or a brush, with a small plus or minus.
private struct SupportActionIcon: View {
    let action: SupportAction
    var body: some View {
        ZStack(alignment:.bottomTrailing) {
            Group {
                if action.isBrush { Image(systemName:"paintbrush.pointed.fill").interfaceFont(14) }
                else { SupportGlyph().frame(width:12,height:17) }
            }.frame(width:20,height:20,alignment:.leading)
            Image(systemName:action.adds ? "plus" : "minus").interfaceFont(8, weight: .black)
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
/// A part's issues: the count of different problems, and a click for all of them. Rows with a place on the model go there.
private struct IssuePill: View {
    let checks: [PlateCheck]
    let go: (PlateCheck) -> Void
    @State private var isOpen = false
    @State private var hovering = false

    var body: some View {
        let rows = PlateChecks.grouped(checks), isError = checks.contains(where: \.isError), tint = isError ? Color.red : AppTheme.warning
        Button { isOpen.toggle() } label: {
            HStack(spacing: 3) {
                Image(systemName: isError ? "exclamationmark.octagon" : "exclamationmark.triangle").interfaceFont(10)
                Text(rows.count.formatted()).interfaceFont(11, weight: .medium).monospacedDigit()
            }
            .foregroundStyle(tint)
            .padding(.leading, 5).padding(.trailing, 7).padding(.vertical, 1)
            .background(tint.opacity(hovering || isOpen ? 0.18 : 0), in: Capsule()) // A fill only on hover, as a button.
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { hovering = $0 }
        .accessibilityLabel(rows.count == 1 ? rows[0][0].title : "\(rows.count) issues")
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(rows, id: \.first?.id) { row(group: $0) }
            }
            .padding(6)
            .frame(width: 300)
            .background(AppTheme.panelBackground)
        }
    }

    @ViewBuilder private func row(group: [PlateCheck]) -> some View {
        let check = group[0]
        if check.layer != nil || check.point != nil || check.kind == .offPlate {
            Button {
                isOpen = false
                DispatchQueue.main.async { go(check) } // Once the popover is gone, so the 3D view gets the keys.
            } label: {
                rowContent(group: group, chevron: true)
            }
            .buttonStyle(SurfaceButtonStyle(cornerRadius: 10, hoverBackground: AppTheme.panelInputHover)) // Same as menu rows.
        } else {
            rowContent(group: group, chevron: false)
        }
    }

    private func rowContent(group: [PlateCheck], chevron: Bool) -> some View {
        let check = group[0]
        return HStack(alignment: .firstTextBaseline, spacing: 9) {
            Circle().fill(check.isError ? Color.red : AppTheme.warning).frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 1) {
                Text(check.title).interfaceFont(12, weight: .medium)
                Text(detail(group)).interfaceFont(11).foregroundStyle(AppTheme.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if chevron { Image(systemName: "chevron.right").interfaceFont(10).foregroundStyle(.tertiary) }
        }
        .padding(8)
        .contentShape(Rectangle())
    }

    /// How many or which layer, when the advice doesn't already say.
    private func detail(_ group: [PlateCheck]) -> String {
        let check = group[0]
        guard check.point != nil else { return check.advice }
        if group.count > 1 { return "\(group.count) spots. \(check.advice)" }
        return check.layer.map { "Layer \(($0 + 1).formatted()). \(check.advice)" } ?? check.advice
    }
}

/// Options for the Supports tool: what a click does, and what's been changed on this part.
private struct SupportToolPanel: View {
    @ObservedObject var workspace: Workspace
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            tools
            confirmation
        }
        // Cancel and OK belong to the section too, so they share its edges.
        .modifier(InsetSection())
    }
    @ViewBuilder private var tools: some View {
        VStack(alignment:.leading,spacing:12) {
            if let part = workspace.supportEditTarget {
                SectionLabel("Tools")
                if part.supports?.enabled == false {
                    Text("Supports are off for this part.").interfaceFont(11).foregroundStyle(.secondary)
                    Button("Turn on") { workspace.setEditedSupportsEnabled(true) }.buttonStyle(SurfaceButtonStyle())
                } else {
                    actions
                    if workspace.supportAction.paint != nil { brush }
                    note(workspace.supportToolNote ?? workspace.supportAction.hint,warn:workspace.supportToolNote != nil)
                    SectionLabel("View").padding(.top,4)
                    views
                }
            } else {
                Text("Edit supports").interfaceFont(12, weight: .semibold)
                note(workspace.selection.isEmpty ? "Click a part to edit its supports." : "Select just one part to edit its supports.",warn:false)
            }
        }
    }
    private var actions: some View {
        HStack(spacing:2) {
            ForEach(SupportAction.allCases) { action in
                Button { workspace.supportAction = action } label: {
                    SupportActionIcon(action:action)
                }.buttonStyle(TrackSegmentStyle(selected:workspace.supportAction == action))
                    .help(action.rawValue)
                    .accessibilityLabel(action.rawValue)
                    .accessibilityAddTraits(workspace.supportAction == action ? .isSelected : [])
            }
        }.modifier(SegmentTrack())
    }
    private var views: some View {
        HStack(spacing:2) {
            ForEach(SupportEditView.allCases) { view in
                Button { workspace.supportEditView = view } label: {
                    // See-through with dots: the see-through cylinder with a dot at its top.
                    Image(systemName:view.symbol).interfaceFont(13)
                        .overlay(alignment: .top) {
                            if view == .seeThroughDots { Circle().frame(width: 5, height: 5).offset(y: -3) }
                        }
                }.buttonStyle(TrackSegmentStyle(selected:workspace.supportEditView == view))
                    .help(view.title)
                    .accessibilityLabel(view.title)
                    .accessibilityAddTraits(workspace.supportEditView == view ? .isSelected : [])
            }
        }.modifier(SegmentTrack())
    }
    private var confirmation: some View {
        EditToolConfirmation(workspace: workspace, clearLabel: "Clear custom edits",
                             canClear: workspace.supportEditTarget?.supports.map { $0.enabled && $0.edits.hasUserChanges } ?? false,
                             clear: workspace.clearSupportEdits)
    }
    private var brush: some View {
        HStack(spacing:8) {
            Text("Brush").interfaceFont(11).foregroundStyle(.secondary)
            Slider(value:$workspace.supportBrushRadius,in:0.5...15).controlSize(.small).labelsHidden()
            Text("\(workspace.supportBrushRadius.formatted(.number.precision(.fractionLength(1)))) mm")
                .font(.system(size:11,design:.monospaced)).monospacedDigit().frame(width:52,alignment:.trailing)
        }
    }
    private func note(_ text: String,warn: Bool) -> some View {
        Text(text).interfaceFont(11).foregroundStyle(warn ? AppTheme.warning : AppTheme.secondaryLabel)
            .fixedSize(horizontal:false,vertical:true)
    }
}

/// The fixed row shares the existing numeric editor and G/R/S readout.
/// Puts all three values of the current transform back. Kept small and quiet: it only appears when there's
/// something to reset, and only brightens on hover.
/// The gizmo's axes: the selected part's own (Local) or the plate's (Global). Only the gizmo; the boxes stay in plate
/// coordinates. Reset, which used to sit here, is in the boxes' right-click menu and Edit › Reset (⌥G, ⌥R, ⌥S).
private struct GizmoAxesButton: View {
    @Environment(\.interfaceSize) private var interfaceSize
    let local: Bool
    let action: () -> Void
    private var help: String { local ? "Local: the gizmo follows the part. Click for Global" : "Global: the gizmo follows the plate. Click for Local" }
    var body: some View {
        // Styled as the toolbar's other buttons (Center, Drop, Auto-Prepare): a setting you flip, not a quiet extra.
        Button(action: action) {
            GizmoAxesGlyph(local: local)
                .frame(width: 14 + interfaceSize.extra, height: 14 + interfaceSize.extra)
                .frame(width: 28 + 2 * interfaceSize.extra, height: 28 + 2 * interfaceSize.extra) // Square, as the toolbar's other buttons.
                .contentShape(Rectangle())
        }
        .buttonStyle(SurfaceButtonStyle(background: AppTheme.panelBackground, cornerRadius: 6))
        .help(help).accessibilityLabel(local ? "Gizmo axes: Local" : "Gizmo axes: Global")
    }
}
/// Three axes from one corner, each with a solid point (two of them; the third runs toward the viewer): square for
/// Global, tilted for Local. Drawn on the reset glyph's 24-unit grid with the same line weight.
private struct GizmoAxesGlyph: View {
    let local: Bool
    var body: some View {
        GeometryReader { g in
            let unit = g.size.width/24
            ZStack {
                GizmoAxesLines(local: local).stroke(style: StrokeStyle(lineWidth: 1.5*unit, lineCap: .round, lineJoin: .round))
                GizmoAxesPoints(local: local).fill()
            }
        }
    }
    /// The glyph's tilt for Local, about the axes' middle, then centred in its box: the outline's middle on the
    /// grid's (upright it sits at (13, 12), tilted at (12.5, 14.9)), raised ¾ unit more since the corner's weight sits low.
    static func tilt(_ local: Bool, _ r: CGRect) -> CGAffineTransform {
        let u = r.width/24, cx = r.minX+11*u, cy = r.minY+13*u
        let turn = local ? CGAffineTransform(translationX: cx, y: cy).rotated(by: -35 * .pi/180).translatedBy(x: -cx, y: -cy) : .identity
        // 1½ units right of the outline's middle too, both ways: centred exactly, it looked left of centre.
        let (dx, dy): (CGFloat, CGFloat) = local ? (1.0, -3.65) : (0.5, -0.75)
        return turn.concatenating(CGAffineTransform(translationX: dx*u, y: dy*u))
    }
}
private struct GizmoAxesLines: Shape {
    let local: Bool
    func path(in r: CGRect) -> Path {
        let u = r.width/24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX+x*u, y: r.minY+y*u) }
        var path = Path()
        path.move(to: p(8,17)); path.addLine(to: p(18,17))
        path.move(to: p(8,17)); path.addLine(to: p(8,7))
        path.move(to: p(8,17)); path.addLine(to: p(4.5,20.5))
        return path.applying(GizmoAxesGlyph.tilt(local, r))
    }
}
private struct GizmoAxesPoints: Shape {
    let local: Bool
    func path(in r: CGRect) -> Path {
        let u = r.width/24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX+x*u, y: r.minY+y*u) }
        var path = Path()
        path.move(to: p(17.5,14.6)); path.addLine(to: p(21.5,17)); path.addLine(to: p(17.5,19.4)); path.closeSubpath()
        path.move(to: p(5.6,7.5)); path.addLine(to: p(8,3.5)); path.addLine(to: p(10.4,7.5)); path.closeSubpath()
        return path.applying(GizmoAxesGlyph.tilt(local, r))
    }
}

/// An arrow that arcs round and lands above a line: back to where it started. Drawn on a 24-unit grid.
private struct ResetGlyph: View {
    var body: some View {
        GeometryReader { g in
            let unit = g.size.width/24
            ZStack {
                ResetGlyphLines().stroke(style: StrokeStyle(lineWidth: 1.5*unit, lineCap: .round, lineJoin: .round))
                ResetGlyphPoint().fill()
            }
        }
    }
}
private struct ResetGlyphLines: Shape {
    func path(in r: CGRect) -> Path {
        let u = r.width/24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX+x*u, y: r.minY+y*u) }
        var path = Path()
        // Over the top from the right, ending low on the left where the point takes over.
        path.addArc(center: p(12.09,9.49), radius: 5.5*u, startAngle: .degrees(10.6), endAngle: .degrees(123), clockwise: true)
        path.move(to: p(4,21)); path.addLine(to: p(20,21))
        return path
    }
}
/// A solid point turned to follow the arc, so it reads as an arrow even at 12 pt.
private struct ResetGlyphPoint: Shape {
    func path(in r: CGRect) -> Path {
        let u = r.width/24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX+x*u, y: r.minY+y*u) }
        var path = Path()
        path.move(to: p(6.2,15.6)); path.addLine(to: p(9.9,11.3)); path.addLine(to: p(10.9,16.2)); path.closeSubpath()
        return path
    }
}

private struct TransformToolbarInputs: View {
    @Environment(\.interfaceSize) private var interfaceSize
    @AppStorage(InterfaceUnit.key) private var interfaceUnit = InterfaceUnit.millimeters.rawValue
    private var unit: InterfaceUnit { InterfaceUnit(rawValue: interfaceUnit) ?? .millimeters }
    @ObservedObject var workspace: Workspace
    let tool: TransformTool

    var body: some View {
        if workspace.instantTransformActive {
            HStack(spacing: 8) {
                if let value = workspace.transformReadout {
                    switch value {
                    case .move(let delta):
                        ForEach(0..<3) { axis in readout(delta[axis] * unit.perMillimeter, unit: unit.rawValue, axis: axis) }
                    case .rotate(let radians):
                        Text(workspace.transformConstraint).interfaceFont(11).foregroundStyle(.secondary)
                        readout(radians * 180 / .pi, unit: "°")
                    case .scale(let factor):
                        let factors = SIMD3<Float>(repeating: 1) + workspace.transformMask * (factor - 1)
                        ForEach(0..<3) { axis in readout(factors[axis] * 100, unit: "%", axis: axis) }
                    }
                } else {
                    Text("Enter a valid value").interfaceFont(11).foregroundStyle(.secondary)
                }
            }
            .accessibilityLabel("Live \(tool.rawValue) transform")
        } else if !workspace.selectedObjects.isEmpty {
            TransformBar(objects: workspace.selectedObjects, tool: tool, apply: workspace.apply,
                         drag: TransformBar.Drag(begin: workspace.beginInteraction,
                                                 preview: { workspace.preview($0, restOnPlate: $1) },
                                                 end: workspace.endInteraction),
                         insetAxisMarkers: true,
                         reset: TransformBar.Reset(action: Self.resetAction(tool),
                                                   enabled: workspace.canReset(Workspace.resetComponent(tool)),
                                                   perform: { workspace.resetTransform(Workspace.resetComponent(tool)) }))
                .id(workspace.selectedObjects.map(\.id))
        }
    }

    private static func resetAction(_ tool: TransformTool) -> ShortcutAction {
        tool == .rotate ? .resetRotation : (tool == .scale ? .resetScale : .resetPosition)
    }
    private func readout(_ number: Float, unit: String, axis: Int? = nil) -> some View {
        Text("\(number.formatted(.number.precision(.fractionLength(2)))) \(unit)")
            .font(.system(size: 11 + interfaceSize.extra, design: .monospaced))
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.horizontal, 8)
            .frame(height: 28 + 2 * interfaceSize.extra) // As the boxes it stands in for.
            .background(AppTheme.panelInputBackground.opacity(0.8), in: RoundedRectangle(cornerRadius: 7))
            .modifier(AxisInputMarker(axis: axis))
    }
}

private struct AxisInputMarker: ViewModifier {
    @Environment(\.interfaceSize) private var interfaceSize
    let axis: Int?
    func body(content: Content) -> some View {
        content.overlay(alignment:.leading) {
            if let axis {
                RoundedRectangle(cornerRadius:1).fill([Color.red,.green,.blue][axis])
                    .frame(width: 2, height: 12 + interfaceSize.extra).padding(.leading,2).allowsHitTesting(false)
            }
        }
    }
}
struct TransformBar: View {
    @Environment(\.interfaceSize) private var interfaceSize
    @AppStorage(InterfaceUnit.key) private var unitRaw = InterfaceUnit.millimeters.rawValue
    private final class ScrubSession {
        var baseline: [SceneObject] = []
        var isMixed = false
    }
    @State private var focusedAxis: Int?
    @State private var scrubSession = ScrubSession()
    let objects: [SceneObject]
    let tool: TransformTool
    let apply: ([UUID: Transform]) -> Void
    /// Dragging a field: a live change recorded as one undo step, like dragging the gizmo.
    struct Drag {
        var begin: () -> Void
        /// The parts' new transforms, and whether they should rest on the plate as they go (turning and resizing).
        var preview: ([UUID: Transform], Bool) -> Void
        var end: () -> Void
    }
    var drag: Drag?
    var insetAxisMarkers = false
    /// The boxes' right-click menu: the tool's reset, named and keyed as in Edit › Reset.
    struct Reset {
        var action: ShortcutAction, enabled: Bool, perform: () -> Void
    }
    var reset: Reset?
    private var unit: InterfaceUnit { InterfaceUnit(rawValue: unitRaw) ?? .millimeters }
    /// What the boxes show: the position in the interface's units, the turn in degrees or the size in percent.
    private var shownValues: [Float?] {
        switch tool {
        case .rotate: return (0..<3).map { SelectionTransform.rotation(of: objects, axis: $0) }
        case .scale: return (0..<3).map { SelectionTransform.scalePercent(of: objects, axis: $0) }
        default:
            let shown = SelectionTransform.placement(of: objects) * unit.perMillimeter
            return [shown.x, shown.y, shown.z]
        }
    }
    /// Typing `value` into an axis's box: the parts' new transforms. `relative`: a drag over mixed values.
    private func setter(_ axis: Int) -> ([SceneObject], Float, Bool) -> [UUID: Transform] {
        switch tool {
        case .rotate: return { source, value, relative in SelectionTransform.rotating(source, axis: axis, to: value, relative: relative) }
        case .scale: return { source, value, relative in SelectionTransform.scaling(source, axis: axis, to: value, relative: relative) }
        default:
            let perMillimeter = unit.perMillimeter
            return { source, value, _ in SelectionTransform.moving(source, axis: axis, to: value / perMillimeter) }
        }
    }
    private var unitLabel: String { tool == .rotate ? "°" : (tool == .scale ? "%" : unit.rawValue) }
    /// Right-click on any box: the tool's reset, then copying all three values as text and pasting three back.
    private var fieldMenu: CommitTransformField.Menu {
        let values = shownValues
        return CommitTransformField.Menu(reset: reset, copy: values.contains(where: { $0 == nil }) ? nil : {
            let text = values.compactMap { $0 }.map { $0.formatted(.number.precision(.fractionLength(0...4)).grouping(.never)) }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text.joined(separator: ", "), forType: .string)
        }, paste: Self.pastedValues() == nil ? nil : {
            guard let pasted = Self.pastedValues() else { return }
            // All three as one change: each axis set in turn on the result of the last.
            var current = objects
            for axis in 0..<3 {
                let next = setter(axis)(current, pasted[axis], false)
                current = current.map { object in var object = object; if let t = next[object.id] { object.transform = t }; return object }
            }
            apply(Dictionary(uniqueKeysWithValues: current.map { ($0.id, $0.transform) }))
        })
    }
    /// Three numbers on the clipboard (as Copy Values writes them, or any text holding exactly three).
    static func pastedValues() -> [Float]? {
        guard let text = NSPasteboard.general.string(forType: .string) else { return nil }
        let numbers = text.matches(of: /-?(?:\d+\.?\d*|\.\d+)/).compactMap { Float($0.output) }
        return numbers.count == 3 && numbers.allSatisfy(\.isFinite) ? numbers : nil
    }
    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<3) { axis in
                HStack(spacing: 6) {
                    if !insetAxisMarkers { axisLabel(axis) }
                    switch tool {
                    case .rotate:
                        field(shownValues[axis], axis: axis, unit: insetAxisMarkers ? "°" : nil, perPoint: 0.5, transforms: setter(axis))
                    case .scale:
                        field(shownValues[axis], axis: axis, unit: insetAxisMarkers ? "%" : nil, perPoint: 0.5, smallest: 0.01,
                              mixedStart: 100, transforms: setter(axis))
                    default:
                        // Shown and typed in the interface's units; an untouched axis keeps its exact millimetres.
                        field(shownValues[axis], axis: axis, unit: insetAxisMarkers ? unit.rawValue : nil,
                              perPoint: unit == .inches ? 0.005 : 0.1, grain: unit == .inches ? 0.01 : 0.1,
                              fineGrain: unit == .inches ? 0.001 : 0.01, smallest: axis == 2 ? 0 : -.infinity, transforms: setter(axis))
                    }
                }
            }
            if !insetAxisMarkers { Text(unitLabel).font(.caption).foregroundStyle(.secondary) }
        }
    }
    private func axisLabel(_ axis: Int) -> some View {
        Text(["X","Y","Z"][axis]).interfaceFont(10, weight: .bold)
            .foregroundStyle([Color.red,.green,.blue][axis])
            .fixedSize().frame(width: 12 + interfaceSize.extra).layoutPriority(1)
    }
    /// `perPoint`: how much a one-point drag changes the value (a tenth of that with Shift held). `grain` and
    /// `fineGrain`: what a drag lands on, and with Shift.
    private func field(_ value: Float?, axis: Int, unit: String?, perPoint: Float, grain: Float = 1, fineGrain: Float = 0.1,
                       smallest: Float = -.infinity, mixedStart: Float = 0,
                       transforms: @escaping ([SceneObject], Float, Bool) -> [UUID: Transform]) -> some View {
        let rests = tool == .rotate || tool == .scale
        let session = scrubSession
        return HStack(spacing: 3) {
            CommitTransformField(value: value, commit: { apply(transforms(objects, $0, false)) }, menu: fieldMenu, focusChanged: { focused in
                if focused { focusedAxis = axis }
                else if focusedAxis == axis { focusedAxis = nil }
            }, scrub: drag.map { drag in
                CommitTransformField.Scrub(perPoint: perPoint, grain: grain, fineGrain: fineGrain, smallest: smallest, mixedStart: mixedStart,
                                           begin: { session.baseline = objects; session.isMixed = value == nil; drag.begin() },
                                           change: { drag.preview(transforms(session.baseline, $0, session.isMixed), rests) },
                                           end: { session.baseline = []; drag.end() })
            })
            if let unit { Text(unit).interfaceFont(10).foregroundStyle(.secondary) }
        }.padding(.leading, insetAxisMarkers ? 10 : 6).padding(.trailing, 6)
            .frame(width: insetAxisMarkers ? nil : 64 + 4 * interfaceSize.extra,
                   height: (insetAxisMarkers ? 28 : 22) + 2 * interfaceSize.extra) // The toolbar's: as tall as the tool group.
            .frame(maxWidth: insetAxisMarkers ? .infinity : nil)
            .modifier(PanelInputSurface(focused: focusedAxis == axis, backgroundOpacity: insetAxisMarkers ? 0.8 : 1))
            .modifier(AxisInputMarker(axis: insetAxisMarkers ? axis : nil))
    }
}

/// Commit a complete number when editing ends, including Tab/click focus changes.
private struct CommitTransformField: NSViewRepresentable {
    @Environment(\.interfaceSize) private var interfaceSize
    private var fontSize: CGFloat { NSFont.smallSystemFontSize + interfaceSize.extra }
    var value: Float?
    let commit: (Float) -> Void
    /// The right-click menu, in place of the text menu (Writing Tools, Speech, AutoFill and so on).
    struct Menu {
        var reset: TransformBar.Reset?
        /// Nil when there's nothing to copy (mixed values) or no three numbers to paste.
        var copy: (() -> Void)?, paste: (() -> Void)?
    }
    var menu: Menu?
    var focusChanged: (Bool) -> Void = { _ in }
    /// Dragging left or right changes the value, like the other number fields; a click without dragging types.
    struct Scrub {
        var perPoint: Float, grain: Float, fineGrain: Float, smallest: Float, mixedStart: Float = 0
        var begin: () -> Void, change: (Float) -> Void, end: () -> Void
    }
    var scrub: Scrub?
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSTextField {
        let field = Editor()
        field.didFocus = { [weak coordinator = context.coordinator] in
            coordinator?.startArrowMonitor()
            coordinator?.parent.focusChanged(true)
        }
        field.scrubbing = { [weak coordinator = context.coordinator] phase, distance, fine in coordinator?.scrubbed(phase, distance, fine) }
        field.contextMenu = { [weak coordinator = context.coordinator] in coordinator?.contextMenu() ?? NSMenu() }
        field.isBezeled = false; field.drawsBackground = false
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.font = .monospacedDigitSystemFont(ofSize: fontSize, weight: .regular)
        field.textColor = AppTheme.fieldTextColor; field.focusRingType = .none
        field.delegate = context.coordinator; context.coordinator.field = field
        field.target = context.coordinator; field.action = #selector(Coordinator.submit(_:))
        field.placeholderString = value == nil ? "—" : nil
        field.stringValue = value.map { context.coordinator.shown($0) } ?? ""
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextField, context: Context) -> CGSize? {
        // Honor SwiftUI's allocated width so the native field cannot overdraw its axis label.
        let naturalHeight = ceil(nsView.cell?.cellSize.height ?? 16)
        return CGSize(width: proposal.width ?? 52, height: min(proposal.height ?? naturalHeight, naturalHeight))
    }
    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if field.font?.pointSize != fontSize { field.font = .monospacedDigitSystemFont(ofSize: fontSize, weight: .regular) }
        field.placeholderString = value == nil ? "—" : nil
        // Keep incomplete numbers (minus sign, decimal point, etc.) intact while typing, and live scrub readouts intact while dragging.
        if field.currentEditor() == nil && !context.coordinator.isScrubbing {
            field.stringValue = value.map { context.coordinator.shown($0) } ?? ""
        }
    }
    /// Report focus even when the user has clicked or tabbed in without typing yet.
    enum ScrubPhase { case begin, change, end }
    private final class Editor: NSTextField {
        var didFocus: (() -> Void)?
        /// Set while the field can be dragged: the phase, points moved since the press, and whether Shift is held.
        var scrubbing: ((ScrubPhase, CGFloat, Bool) -> Void)?
        private var allowingClickFocus = false
        /// Replaces both the field's menu and, while typing, the field editor's.
        var contextMenu: (() -> NSMenu)?

        override func menu(for event: NSEvent) -> NSMenu? { contextMenu?() ?? super.menu(for: event) }
        /// A right-click (or Control-click) comes here even while typing, rather than to the field editor, so our menu
        /// opens straight away: the system's text menu is never built, so it can't flash first.
        override func hitTest(_ point: NSPoint) -> NSView? {
            let hit = super.hitTest(point)
            guard hit != nil, contextMenu != nil, let event = NSApp.currentEvent else { return hit }
            if event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)) { return self }
            return hit
        }
        override func rightMouseDown(with event: NSEvent) {
            guard let contextMenu else { super.rightMouseDown(with: event); return }
            NSMenu.popUpContextMenu(contextMenu(), with: event, for: self)
        }
        /// The field editor asks its delegate (this field) for its menu while typing.
        /// Named for AppKit: Swift would otherwise export it as textView:menu:for:at:, which the field editor never calls.
        @objc(textView:menu:forEvent:atIndex:)
        func textView(_ textView: NSTextView, menu: NSMenu, for event: NSEvent, at charIndex: Int) -> NSMenu? {
            contextMenu?() ?? menu
        }

        override func becomeFirstResponder() -> Bool {
            let accepted = super.becomeFirstResponder()
            if accepted {
                ShortcutSettings.shared.setEditingText(true)
                reportFocus()
            }
            return accepted
        }

        /// A press would otherwise focus the field (and start typing) before mouseDown runs, so a drag could never
        /// begin. On a press it waits for mouseDown to tell a drag from a click; Tab and clicks still focus it.
        override var acceptsFirstResponder: Bool {
            if !allowingClickFocus, scrubbing != nil, currentEditor() == nil, NSApp.currentEvent?.type == .leftMouseDown { return false }
            return super.acceptsFirstResponder
        }

        override func resetCursorRects() {
            if scrubbing != nil, currentEditor() == nil { addCursorRect(bounds, cursor: .resizeLeftRight) }
            else { super.resetCursorRects() }
        }

        override func mouseDown(with event: NSEvent) {
            if event.modifierFlags.contains(.control), let contextMenu {
                NSMenu.popUpContextMenu(contextMenu(), with: event, for: self); return
            }
            // Not typing yet: a drag of 3 points or more changes the value; a plain click starts typing.
            guard let scrubbing, currentEditor() == nil, let window else {
                super.mouseDown(with: event); reportFocus(); return
            }
            let start = event.locationInWindow
            var dragging = false
            while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
                if next.type == .leftMouseUp { break }
                let distance = next.locationInWindow.x - start.x
                if !dragging, abs(distance) >= 3 { dragging = true; scrubbing(.begin, 0, false) }
                if dragging { scrubbing(.change, distance, next.modifierFlags.contains(.shift)) }
            }
            if dragging { scrubbing(.end, 0, false) }
            else {
                allowingClickFocus = true
                window.makeFirstResponder(self)
                allowingClickFocus = false
            }
        }

        override func textDidEndEditing(_ notification: Notification) {
            super.textDidEndEditing(notification)
            window?.invalidateCursorRects(for: self)
            DispatchQueue.main.async { ShortcutSettings.shared.syncEditingText() }
        }

        private func reportFocus() {
            DispatchQueue.main.async { [weak self] in
                guard let self, let editor = self.currentEditor(),
                      self.window?.firstResponder === editor else { return }
                self.didFocus?()
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: CommitTransformField
        @MainActor func contextMenu() -> NSMenu {
            let menu = NSMenu()
            menu.allowsContextMenuPlugIns = false // No Services.
            menu.autoenablesItems = false
            guard let contents = parent.menu else { return menu }
            if let reset = contents.reset {
                let item = NSMenuItem(title: reset.action.menuTitle, action: #selector(resetChosen), keyEquivalent: "")
                item.target = self; item.isEnabled = reset.enabled
                if let binding = ShortcutSettings.shared.binding(reset.action), binding.key.count == 1 {
                    item.keyEquivalent = binding.key
                    item.keyEquivalentModifierMask = NSEvent.ModifierFlags(binding)
                }
                menu.addItem(item)
                menu.addItem(.separator())
            }
            for (title, action, enabled) in [("Copy Values", #selector(copyChosen), contents.copy != nil),
                                             ("Paste Values", #selector(pasteChosen), contents.paste != nil)] {
                let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
                item.target = self; item.isEnabled = enabled
                menu.addItem(item)
            }
            return menu
        }
        @objc private func resetChosen() { parent.menu?.reset?.perform() }
        @objc private func copyChosen() { parent.menu?.copy?() }
        @objc private func pasteChosen() { field?.window?.makeFirstResponder(nil); parent.menu?.paste?() }
        var dirty = false
        /// The value when a drag began; each step is worked out from it, so rounding doesn't add up.
        private var scrubStart: Float?
        /// While dragging: the decimals the step needs, always shown (12.0, 12.1…) so the number keeps its length.
        private var scrubDecimals: Int?
        var isScrubbing: Bool { scrubStart != nil }
        weak var field: NSTextField?
        private var arrowMonitor: Any?
        init(_ parent: CommitTransformField) { self.parent = parent }
        deinit { if let arrowMonitor { NSEvent.removeMonitor(arrowMonitor) } }
        func startArrowMonitor() {
            guard arrowMonitor == nil else { return }
            arrowMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let field = self.field, event.window === field.window,
                      let editor = field.currentEditor() as? NSTextView,
                      field.window?.firstResponder === editor,
                      (event.keyCode == 126 || event.keyCode == 125),
                      event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return event }
                let mag: Float = event.modifierFlags.contains(.shift) ? 5 : 1
                self.stepValue(by: event.keyCode == 126 ? mag : -mag, field: field, textView: editor)
                return nil
            }
        }
        func stopArrowMonitor() {
            if let arrowMonitor { NSEvent.removeMonitor(arrowMonitor) }; arrowMonitor = nil
        }
        func shown(_ value: Float) -> String {
            if let scrubDecimals { return value.formatted(.number.precision(.fractionLength(scrubDecimals))) }
            return value.formatted(.number.precision(.fractionLength(0...2)))
        }
        func scrubbed(_ phase: ScrubPhase, _ distance: CGFloat, _ fine: Bool) {
            guard let scrub = parent.scrub else { return }
            switch phase {
            case .begin: scrubStart = parent.value ?? scrub.mixedStart; scrub.begin()
            case .change:
                guard let start = scrubStart else { return }
                // Lands on tidy steps (finer with Shift, which also drags slower), so the field doesn't flicker
                // through long decimals.
                let grain = fine ? scrub.fineGrain : scrub.grain
                let raw = start + Float(distance) * scrub.perPoint * (fine ? 0.1 : 1)
                var next = (raw / grain).rounded() * grain
                if next < scrub.smallest { next = (scrub.smallest / grain).rounded(.up) * grain }
                scrubDecimals = max(0, Int((-log10(grain) - 0.001).rounded(.up))) // 1 → 0, 0.1 → 1, 0.01 → 2
                field?.stringValue = shown(next)
                scrub.change(next)
            case .end:
                scrubStart = nil; scrubDecimals = nil; scrub.end()
                if let field, field.currentEditor() == nil {
                    field.stringValue = parent.value.map(shown) ?? ""
                }
            }
        }
        func controlTextDidChange(_ notification: Notification) { dirty = true }
        func finish(_ field: NSTextField) {
            guard dirty else { return }
            dirty = false
            let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let evaluated = NumericExpression.evaluate(text), evaluated.isFinite else {
                field.stringValue = parent.value.map(shown) ?? ""
                return
            }
            let raw = Float(evaluated)
            guard raw.isFinite else {
                field.stringValue = parent.value.map(shown) ?? ""
                return
            }
            let smallest = parent.scrub?.smallest ?? -.infinity
            let number = max(smallest, raw)
            field.stringValue = shown(number)
            guard parent.value == nil || number != parent.value else { return }
            // Set the local value first so Enter followed by focus loss commits only once.
            parent.value = number
            parent.commit(number)
        }
        func controlTextDidBeginEditing(_ notification: Notification) {
            startArrowMonitor()
            parent.focusChanged(true)
        }
        func controlTextDidEndEditing(_ notification: Notification) {
            stopArrowMonitor()
            parent.focusChanged(false)
            if let field = notification.object as? NSTextField { finish(field) }
        }
        @objc func submit(_ field: NSTextField) {
            finish(field)
            field.window?.focusViewport()
        }
        private func stepValue(by step: Float, field: NSTextField, textView: NSTextView) {
            let text = textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
            let base: Float
            if let evaluated = NumericExpression.evaluate(text), evaluated.isFinite, Float(evaluated).isFinite {
                base = Float(evaluated)
            } else {
                base = parent.value ?? parent.scrub?.mixedStart ?? 0
            }
            let smallest = parent.scrub?.smallest ?? -.infinity
            let next = max(smallest, ((base + step) * 1000).rounded() / 1000)
            let formatted = shown(next)
            dirty = false
            field.stringValue = formatted
            textView.string = formatted
            textView.selectAll(nil)
            parent.value = next
            parent.commit(next)
        }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            guard let field = control as? NSTextField else { return false }
            if command == #selector(NSResponder.cancelOperation(_:)) {
                dirty = false
                field.stringValue = parent.value.map(shown) ?? ""
                field.window?.focusViewport()
                return true
            }
            switch command {
            case #selector(NSResponder.moveUp(_:)):
                stepValue(by: (NSApp.currentEvent?.modifierFlags.contains(.shift) == true) ? 5 : 1, field: field, textView: textView)
                return true
            case #selector(NSResponder.moveDown(_:)):
                stepValue(by: (NSApp.currentEvent?.modifierFlags.contains(.shift) == true) ? -5 : -1, field: field, textView: textView)
                return true
            case #selector(NSResponder.moveUpAndModifySelection(_:)):
                stepValue(by: 5, field: field, textView: textView)
                return true
            case #selector(NSResponder.moveDownAndModifySelection(_:)):
                stepValue(by: -5, field: field, textView: textView)
                return true
            default:
                return false
            }
        }
    }
}

extension NSWindow {
    /// Ends any field editing and hands keys back to the viewport, so its shortcuts work straight away.
    /// The viewport is the window's initial responder; without it on screen, focus simply clears.
    func focusViewport() {
        makeFirstResponder(nil)
        if let viewport = initialFirstResponder, viewport.window === self { makeFirstResponder(viewport) }
    }
}

/// Persistent printer context: quick selector; full configuration lives in Settings → Printers.
/// The printer for this plate: its name, or "Add printer" in the yellow of an unfilled must-have.
/// Opens a popover (like the resin picker and the printer status) to switch, connect or disconnect printers.
struct HeaderPrinterControl: View {
    @ObservedObject var store: PrinterStore
    @ObservedObject var printer: PrinterLink
    /// Watched so the debug switcher's states reach the selector.
    @ObservedObject var status: PrinterStatusModel
    @Environment(\.interfaceSize) private var interfaceSize
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    @State private var isOpen = false
    @State private var hovered = false
    /// The menu row under the pointer: while it's another row, the chosen one drops its fill (one fill at a time).
    @State private var hoveredRow: String?
    /// A printer set up manually being connected (the Add a printer search, for its model).
    @State private var connecting: PrinterConfig?

    var body: some View {
        let override = status.debug.selectorName
        let missing = override == nil ? store.selected == nil : status.debug == .noPrinter || status.debug == .noPrinterNoResin
        let name = override ?? store.selected?.name ?? "Add printer"
        Button { isOpen.toggle() } label: {
            // Looks the same chosen or not, except for the yellow. The connection shows on the header's Send/status button.
            HStack(spacing: 5) {
                Image(nsImage: .resinPrinter(size: 14)).renderingMode(.template)
                Text(name).interfaceFont(13).lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.down").interfaceFont(9, weight: .semibold)
            }
            .foregroundStyle(missing ? AppTheme.warning : AppTheme.label)
            .padding(.horizontal, 14)
            .frame(maxWidth: 222)
            .frame(height: HeaderControlMetrics.height + 2 * interfaceSize.extra)
            .background(missing ? AppTheme.warning.opacity(hovered || isOpen ? 0.18 : 0.12)
                                : Color.primary.opacity(hovered || isOpen ? 0.08 : 0),
                        in: RoundedRectangle(cornerRadius: HeaderControlMetrics.cornerRadius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: HeaderControlMetrics.cornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { hovered = $0 }
        .help(missing ? "Add your printer" : "\(name): \(printer.statusText)")
        .accessibilityLabel("\(name), \(printer.statusText). Printer selector")
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            printerList.background(AppTheme.panelBackground)
        }
        .sheet(item: $connecting) { printer in PrinterSheet(store: store, mode: .connect(printer)) }
    }

    private var printerList: some View {
        let rowHeight = 29 + 2 * interfaceSize.extra
        return VStack(spacing: 0) {
            if !store.printers.isEmpty {
                VStack(spacing: 0) {
                    ForEach(store.printers) { config in printerRow(config, height: rowHeight) }
                }
                .padding(Self.inset)
                AppTheme.propertySeparator.frame(height: 1)
            }
            if let selected = store.selected, selected.host.isEmpty {
                // Set up manually: connecting it starts with finding it on the network.
                Button { isOpen = false; connecting = selected } label: {
                    Text("Connect \(selected.name)…").frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10).frame(height: rowHeight)
                }
                .buttonStyle(SurfaceButtonStyle(cornerRadius: Self.rowRadius))
                .onHover { trackHover("connect", $0) }
                .padding([.horizontal, .top], Self.inset)
            }
            Button { isOpen = false; SettingsRootView.showPrinters(openSettings) } label: {
                Text("Manage printers…").frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10).frame(height: rowHeight)
            }
            .buttonStyle(SurfaceButtonStyle(cornerRadius: Self.rowRadius))
            .onHover { trackHover("manage", $0) }
            .padding(Self.inset)
        }
        .interfaceFont(12)
        .frame(minWidth: 250)
        .fixedSize() // At least 250, wider for a longer name.
    }

    /// Rows sit concentric with the popover's rounded corners: its radius minus the inset.
    private static let inset: CGFloat = 6, rowRadius: CGFloat = 10

    /// Pick a printer. Connecting is the header's job.
    /// Name over status, like the mock. On the connected P1 the camera button sits inside the selected row's highlight.
    private func printerRow(_ config: PrinterConfig, height: CGFloat) -> some View {
        let selected = config.id == store.selectedID
        let camera = selected && config.model.hasCamera && printer.phase == .online
        return Button {
            isOpen = false
            // Picking a printer connects to it; the header button shows "Connecting…" meanwhile.
            if !selected { store.select(config.id) }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "checkmark").opacity(selected ? 1 : 0)
                VStack(alignment: .leading, spacing: 2) {
                    Text(config.name).lineLimit(1)
                    // Green while it's connected, like the dot on Send to printer; an empty ring otherwise.
                    HStack(spacing: 5) {
                        if selected, printer.phase == .online { Circle().fill(.green).frame(width: 6, height: 6) }
                        else { Circle().strokeBorder(AppTheme.secondaryLabel.opacity(0.7), lineWidth: 1).frame(width: 6, height: 6) }
                        Text(selected ? printer.connectionMenuStatus : "Not connected")
                    }
                    .interfaceFont(11).foregroundStyle(AppTheme.secondaryLabel.opacity(0.7)).lineLimit(1)
                }
                Spacer(minLength: 0)
                if camera { Color.clear.frame(width: 26, height: 24) } // Room for the camera button on top.
            }
            .padding(.horizontal, 10).padding(.vertical, 6).frame(minHeight: height)
        }
        .buttonStyle(SurfaceButtonStyle(cornerRadius: Self.rowRadius,
                                        selected: selected && (hoveredRow == nil || hoveredRow == config.id.uuidString), quietSelection: true))
        .help(selected ? "" : "Use this printer")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .overlay(alignment: .trailing) {
            // The camera, any time the printer is connected (the printing popover only exists during a print).
            if camera {
                Button {
                    isOpen = false
                    openWindow(id: CameraWindowState.id)
                } label: {
                    Image(systemName: "video").interfaceFont(11)
                        .frame(width: 26, height: 24)
                }
                // No fill of its own until hovered, then clearly brighter than the row's fill beneath it.
                .buttonStyle(SurfaceButtonStyle(cornerRadius: 6, hoverBackground: AppTheme.controlSelection))
                .padding(.trailing, 8)
                .help("Open the printer camera")
                .accessibilityLabel("Printer camera")
            }
        }
        .onHover { trackHover(config.id.uuidString, $0) }
    }

    private func trackHover(_ row: String, _ inside: Bool) {
        if inside { hoveredRow = row } else if hoveredRow == row { hoveredRow = nil }
    }
}

/// Add a printer (see `AddPrinterSheet`), connect one set up manually, or edit a saved one's name and address.
struct PrinterSheet: View {
    enum Mode: Identifiable {
        case add, connect(PrinterConfig), edit(PrinterConfig)
        var id: String {
            switch self {
            case .add: "add"
            case .connect(let p): "connect-" + p.id.uuidString
            case .edit(let p): p.id.uuidString
            }
        }
    }
    @ObservedObject var store: PrinterStore
    let mode: Mode

    var body: some View {
        switch mode {
        case .add: AddPrinterSheet(store: store)
        case .connect(let printer): AddPrinterSheet(store: store, connecting: printer)
        case .edit(let printer): EditPrinterSheet(store: store, editing: printer)
        }
    }
}

/// A saved printer's name and address.
private struct EditPrinterSheet: View {
    @ObservedObject var store: PrinterStore
    let editing: PrinterConfig
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var host = ""
    @State private var password = ""
    @State private var confirmRemove = false
    @StateObject private var discovery = PrinterDiscovery()

    private var model: PrinterModel { editing.model }
    private var passwordOK: Bool { !model.needsPassword || password.count <= 8 }
    /// Found printers of this model at another address.
    private var nearby: [PrinterDiscovery.Found] {
        discovery.found.filter { $0.matches(model) && $0.host != host }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Edit printer").font(.title2.bold())
            HStack(spacing: 10) {
                ResinPrinterIcon(size: 26).foregroundStyle(.secondary)
                VStack(alignment: .leading) { Text(model.rawValue).font(.headline); Text(model.details).font(.caption).foregroundStyle(.secondary) }
            }
            if model.connection == .anycubicLAN {
                VStack(alignment: .leading, spacing: 6) {
                    Text("On the printer").font(.headline)
                    Text("Open Settings → Network and turn on **LAN Mode**. Its IP address is shown there.")
                        .fixedSize(horizontal: false, vertical: true)
                    Text("LAN Mode stops the Anycubic cloud app from reaching the printer until you turn it off again.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            TextField("Name", text: $name).textFieldStyle(.roundedBorder)
            TextField("IP address (optional), e.g. 192.168.1.50", text: $host).textFieldStyle(.roundedBorder).onSubmit(commit)
            if model.needsPassword {
                SecureField("Network password, from the printer’s screen", text: $password).textFieldStyle(.roundedBorder).onSubmit(commit)
                if !passwordOK { Text("The printer’s password has at most 8 characters.").font(.caption).foregroundStyle(.orange) }
            }
            if let problem = PrinterStore.validate(host: host) { Text(problem).font(.caption).foregroundStyle(.orange) }
            else if host.trimmingCharacters(in: .whitespaces).isEmpty {
                Text("Without an IP address you can still export print files for it. Add the address later to connect.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if !nearby.isEmpty {
                HStack(spacing: 6) {
                    Text("Found:").font(.caption).foregroundStyle(.secondary)
                    ForEach(nearby) { printer in
                        Button(printer.host) { host = printer.host }.controlSize(.small)
                            .help(printer.note ?? "Use this printer’s address")
                    }
                }
            }
            HStack {
                DialogActionButton(title: "Cancel", kind: .plain) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                DialogActionButton(title: "Remove Printer", kind: .destructive) { confirmRemove = true }
                    .confirmationDialog("Remove \(editing.name)?", isPresented: $confirmRemove) {
                        Button("Remove", role: .destructive) { store.remove(editing.id); dismiss() }
                    } message: { Text("Resinroom forgets this printer. Nothing on the printer changes.") }
                DialogActionButton(title: "Save", kind: .primary, action: commit).keyboardShortcut(.defaultAction)
                    .disabled(PrinterStore.validate(host: host) != nil || !passwordOK)
            }
        }
        .padding(28).frame(width: 460)
        .onAppear {
            name = editing.name; host = editing.host; discovery.start()
            if model.needsPassword { password = PrinterPasswords.get(editing.id) ?? "" }
        }
        .onDisappear { discovery.stop() }
    }

    private func commit() {
        guard PrinterStore.validate(host: host) == nil, passwordOK else { return }
        var printer = editing
        printer.name = name.trimmingCharacters(in: .whitespaces).isEmpty ? model.defaultName : name
        printer.host = host.trimmingCharacters(in: .whitespaces); store.update(printer, password: model.needsPassword ? password : nil)
        dismiss()
    }
}

/// One support switch controls both the viewport and print output. Diameters are shown; radii are stored.
struct SupportSettingsView: View {
    @ObservedObject var workspace: Workspace
    @State private var advancedExpanded = false

    var body: some View {
        PrintSettingsCard {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Supports")
                    Text(selectionTitle).interfaceFont(10, weight: .regular)
                        .foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Toggle("Supports", isOn: Binding(get: { workspace.editedSupportsEnabled }, set: { on in
                    // Turning supports off mid-edit drops what was being edited, as Cancel would, before switching off.
                    if !on && workspace.tool == .supports { workspace.cancelSupportEdits() }
                    workspace.setEditedSupportsEnabled(on)
                }))
                    .labelsHidden()
                    .toggleStyle(NeutralSwitchStyle())
                    .controlSize(.mini)
            }
        } content: {
            VStack(alignment: .leading, spacing: 8) {
                presetPicker.modifier(DimWhenDisabled()).disabled(!workspace.editedSupportsEnabled && !workspace.selectedSupportsMixed)
                structurePicker.modifier(DimWhenDisabled()).disabled(!workspace.editedSupportsEnabled && !workspace.selectedSupportsMixed)
                groupDivider
                // With Supports off there's nothing here to change, so the section folds away and fades. It opens again as
                // it was once Supports is back on.
                let available = workspace.editedSupportsEnabled || workspace.selectedSupportsMixed
                disclosure("Advanced settings", expanded: advancedExpanded && available, available: available) {
                    NSApp.keyWindow?.focusViewport()
                    advancedExpanded.toggle()
                }
                if available && advancedExpanded {
                    advancedSettings.modifier(InsetSection())
                }
                // Printed straight on the plate, the first layers squash a little: this much is added back.
                if !workspace.editedSupportsEnabled && !workspace.selectedSupportsMixed {
                    field("Bottom correction", \.bottomCorrection, unit: "mm", range: 0...3, step: 0.05)
                        .help("Printed without supports, the first layers squash against the plate. This adds the height back. Takes effect when no part on the plate has supports.")
                        .modifier(InsetSection())
                }
                groupDivider
                disclosure("Edit Supports", expanded: workspace.tool == .supports,
                           available: workspace.tool == .supports || workspace.supportEditTarget?.supports?.enabled == true) {
                    NSApp.keyWindow?.focusViewport()
                    if workspace.tool == .supports {
                        workspace.confirmSupportEdits()
                    } else {
                        workspace.tool = .supports
                    }
                }
                .help(workspace.supportEditTarget == nil ? "Select one object to edit its supports" : "Add, remove, or paint supports")
                if workspace.tool == .supports {
                    SupportToolPanel(workspace: workspace)
                }
            }
            .font(.caption)
        }
    }

    /// A section header. When it can't be used it fades by the same amount as every other unavailable row.
    private func disclosure(_ title: String, expanded: Bool, available: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .interfaceFont(9, weight: .semibold)
                    .foregroundStyle(.secondary)
            }
            .interfaceFont(12)
            .padding(.horizontal, 4)
            .frame(minHeight: 26)
            .contentShape(Rectangle())
            .opacity(available ? 1 : DimWhenDisabled.faded)
        }
        .buttonStyle(SurfaceButtonStyle(cornerRadius: 5))
        .disabled(!available)
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
    }

    private var advancedSettings: some View {
        VStack(alignment: .leading, spacing: 8) {
            if workspace.selectedSupportsMixed {
                Text("Mixed settings · Edits apply to the selected objects.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            field("Tip diameter", \.tipRadius, unit: "mm", scale: 2, range: 0.2...0.8, step: 0.05)
                .help("How wide each tip is where it touches the part.")
            field("Pillar diameter", \.pillarRadius, unit: "mm", scale: 2, range: 0.9...2.5, step: 0.1)
            field("Spacing", \.spacing, unit: "mm", range: 1.5...6, step: 0.1)
                .help("How far apart supports are. The row along an edge is two thirds of this.")
            field("Lift above base", \.elevation, unit: "mm", range: 2...10, step: 0.5)
            field("Base thickness", \.padThickness, unit: "mm", range: 0.3...3, step: 0.1)
                .help("Thinner bases (0.5 mm) flex and peel off more easily. Thicker solid bases act as a rigid pry slab.")
            field("Overhang angle", \.overhangAngle, unit: "°", range: 30...70, step: 1)
                .help("Downward faces up to this angle use full support density.")
            field("Edge offset", \.edgeOffset, unit: "mm", range: 0...1.5, step: 0.05)
                .help("How far tips stay in from an edge, so taking them off doesn't chip it.")
            if workspace.editedSupportSettings.structure == .lattice {
                field("Lattice size", \.latticeSize, unit: "mm", range: 3...12, step: 0.5)
                    .help("How far apart the lattice pillars stand, and how tall each braced cell is.")
            } else if workspace.editedSupportSettings.structure == .classic {
                supportToggle("Share pillars", \.bundling)
                    .help("Lets nearby tall supports branch from one pillar.")
            }
            supportToggle("Scraper edge", \.padBevel)
                .help("Tapers the edge of the base into a wedge so a scraper can get under it.")
            supportToggle("Perforated base", \.padPerforated)
                .help("Punches circular holes through the base to cut plate adhesion and help it flex cleanly off the plate.")
            supportToggle("Supports on the part", \.onPart)
                .help("Only where nothing can reach from the base: a support may stand on the part below. It leaves a mark there.")
            if workspace.selectedObjects.contains(where: { $0.adjustments.hollow?.enabled == true }) {
                supportToggle("Inside hollow", \.insideHollow)
                    .help("Supports the ceiling inside a hollowed part. They're sealed in and can't be removed.")
            }
            if let report = workspace.selectedSupportReport {
                Text(report.summary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else if workspace.supportPlanning {
                Text("Planning supports…").foregroundStyle(.secondary)
            }
        }
        .disabled(!workspace.editedSupportsEnabled && !workspace.selectedSupportsMixed)
    }

    private func supportToggle(_ title: String, _ key: WritableKeyPath<SLASupports.Settings, Bool>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Toggle(title, isOn: supportBinding(key))
                .labelsHidden().toggleStyle(NeutralSwitchStyle()).controlSize(.mini)
        }
        .modifier(DimWhenDisabled())
    }

    private var selectionTitle: String {
        let selected = workspace.selectedObjects
        return selected.count == 1 ? selected[0].name : "\(selected.count) objects selected"
    }
    /// Light, Medium and Heavy change contact density and sizing. Edited values appear as Custom.
    private var presetPicker: some View {
        let presets = SLASupports.Settings.Preset.allCases
        let levels = presets.map { DropdownOption($0.rawValue) }
        let options = levels.contains(where: { $0.value == presetLabel })
            ? levels : [DropdownOption(presetLabel)] + levels

        return HStack {
            Text("Preset")
            Spacer()
            NeutralDropdown(selection: Binding(get: { presetLabel }, set: { value in
                guard let preset = SLASupports.Settings.Preset(rawValue: value) else { return }
                NSApp.keyWindow?.focusViewport()
                var settings = SLASupports.Settings(preset: preset)
                settings.padBevel = workspace.editedSupportSettings.padBevel
                settings.padPerforated = workspace.editedSupportSettings.padPerforated
                settings.bundling = workspace.editedSupportSettings.bundling
                settings.insideHollow = workspace.editedSupportSettings.insideHollow
                settings.onPart = workspace.editedSupportSettings.onPart
                settings.structure = workspace.editedSupportSettings.structure
                workspace.editSupportSettings { $0 = settings }
            }), options: options, label: "Support preset", fontSize: 12, singleChevron: true)
            .frame(width: 88)
        }
        .interfaceFont(12)
        // Lined up with the section headings below (Advanced settings, Edit Supports).
        .padding(.leading, 4)
    }

    /// How the supports are arranged, whatever the preset: beside it, since it changes the whole result as much.
    private var structurePicker: some View {
        let structures = Set(workspace.selectedObjects.compactMap { $0.supports?.settings.structure.label })
        let label = structures.count > 1 ? "Mixed" : workspace.editedSupportSettings.structure.label
        let options = SLASupports.Settings.Structure.allCases.map { DropdownOption($0.label) }
        return HStack {
            Text("Structure")
            Spacer()
            NeutralDropdown(selection: Binding(get: { label }, set: { value in
                guard let structure = SLASupports.Settings.Structure.allCases.first(where: { $0.label == value }) else { return }
                NSApp.keyWindow?.focusViewport()
                workspace.editSupportSettings { $0.structure = structure }
            }), options: label == "Mixed" ? [DropdownOption(label)] + options : options, label: "Support structure",
            fontSize: 12, singleChevron: true)
            .frame(width: 88)
        }
        .interfaceFont(12)
        .padding(.leading, 4)
        .help("Classic: a pillar for each tip. Branched: fewer, thicker pillars that fork out to the tips, for less resin. Lattice: pillars on an even grid, braced to each other all the way up. It crushes and snaps off easily.")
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
    private func field(_ label: String, _ path: WritableKeyPath<SLASupports.Settings, Double>, unit: String, scale: Double = 1,
                       range: ClosedRange<Double>, step: Double) -> some View {
        HStack {
            Text(label)
            Spacer(minLength: 12)
            let mixed = workspace.supportValueIsMixed(path)
            DragNumberField(value: Binding(get: { workspace.editedSupportSettings[keyPath: path] * scale },
                                               set: { value in
                                                   workspace.editSupportSettings { $0[keyPath: path] = value / scale }
                                               }),
                               label: label,unit:unit,mixed:mixed,range:range,step:step)
        }
        .modifier(DimWhenDisabled())
    }
}


/// A number you can drag or type. Dragging left or right moves it through its usual range, and the fill behind the number
/// shows where it sits in that range; supports are replanned when you let go. Clicking turns it into an ordinary text
/// field, which also takes values outside the range.
struct DragNumberField: View {
    @Binding var value: Double
    let label: String
    let unit: String
    var mixed = false
    let range: ClosedRange<Double>
    let step: Double
    var width: CGFloat = 104
    @FocusState private var focused: Bool
    @State private var editing = false
    /// What's typed while editing. Only a typed or dragged number is written back, even one equal to the hidden value,
    /// so a Mixed field takes whatever you enter and leaving it untouched changes nothing.
    @State private var typed = ""
    @State private var dragged: Double?
    @State private var dragStart: Double?
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled
    private var shown: Double { dragged ?? value }
    private var fraction: CGFloat {
        guard isEnabled, !mixed || dragged != nil else { return 0 }
        return CGFloat(min(1,max(0,(shown-range.lowerBound)/(range.upperBound-range.lowerBound))))
    }
    var body: some View {
        HStack(spacing:4) {
            ZStack(alignment: .trailing) {
                if editing {
                    TextField(mixed ? "Mixed" : "", text: $typed)
                        .textFieldStyle(.plain).multilineTextAlignment(.trailing)
                        .foregroundStyle(AppTheme.label).focused($focused).accessibilityLabel(label)
                        .onSubmit { commitTyped(); editing = false }
                        // Escape leaves the field as it was and hands the keys back to the viewport.
                        .onExitCommand { editing = false; focused = false; NSApp.keyWindow?.focusViewport() }
                } else if mixed && dragged == nil {
                    Text("Mixed").foregroundStyle(.secondary)
                } else {
                    Text(shown,format:.number.precision(.fractionLength(0...2))).foregroundStyle(AppTheme.label).monospacedDigit()
                }
            }.frame(maxWidth: .infinity,alignment: .trailing)
            Text(unit).interfaceFont(10).foregroundStyle(.secondary)
                .frame(width:20,alignment:.trailing).allowsHitTesting(false)
        }.padding(.horizontal,8).frame(width:width,height:26)
            .background(alignment: .leading) {
                Rectangle().fill(AppTheme.label.opacity(0.1)).frame(width: width*fraction)
                    .clipShape(RoundedRectangle(cornerRadius:7,style:.continuous).size(width: width,height: 26))
                    .allowsHitTesting(false)
            }
            .modifier(PanelInputSurface(focused:editing && focused))
            .contentShape(Rectangle())
            .gesture(editing ? nil : DragGesture(minimumDistance: 3).onChanged { drag in
                let start = dragStart ?? (mixed ? (range.lowerBound+range.upperBound)/2 : value)
                dragStart = start
                let moved = start+Double(drag.translation.width/width)*(range.upperBound-range.lowerBound)
                dragged = min(range.upperBound,max(range.lowerBound,(moved/step).rounded()*step))
            }.onEnded { _ in
                if let dragged, dragged != value || mixed { value = dragged }
                dragged = nil; dragStart = nil
            })
            .simultaneousGesture(editing ? nil : TapGesture().onEnded {
                typed = mixed ? "" : value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
                editing = true
                DispatchQueue.main.async { focused = true }
            })
            .onChange(of: focused) { _, isFocused in if !isFocused, editing { commitTyped(); editing = false } }
            // Set on every move, not pushed once on entering: typing swaps in the text cursor, and when typing ends
            // (Enter, Escape, clicking away) the next move inside brings the drag cursor straight back.
            .onContinuousHover { phase in
                switch phase {
                case .active:
                    hovering = true
                    if !editing { NSCursor.resizeLeftRight.set() }
                case .ended:
                    hovering = false
                    NSCursor.arrow.set()
                }
            }
            .onChange(of: editing) { _, isEditing in if !isEditing && hovering { NSCursor.resizeLeftRight.set() } }
            .onDisappear { if hovering { NSCursor.arrow.set(); hovering = false } }
            .accessibilityElement(children: editing ? .contain : .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(mixed ? "Mixed" : "\(shown.formatted(.number.precision(.fractionLength(0...2)))) \(unit)")
            .accessibilityAdjustableAction { direction in
                guard !editing else { return }
                let next = (mixed ? range.lowerBound : value)+(direction == .increment ? step : -step)
                value = min(range.upperBound,max(range.lowerBound,(next/step).rounded()*step))
            }
    }

    /// Writes what was typed, if it's a number. Empty or unchanged text in a field that wasn't Mixed leaves it alone.
    private func commitTyped() {
        let text = typed.trimmingCharacters(in: .whitespaces)
        guard let typedNumber = NumericExpression.evaluate(text), typedNumber.isFinite else { return }
        // Outside what the setting allows, it goes to the nearest end of its range.
        let number = min(range.upperBound, max(range.lowerBound, typedNumber))
        if !mixed && number == value { return }
        value = number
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
        case .online: printer.workState == nil || ["free","idle"].contains(printer.workState ?? "") ? .green : .yellow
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
        }.interfaceFont(10, weight: .medium)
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
        // In a hidden folder the part shows as hidden and its eye waits: showing the folder brings back its own setting.
        control.workspace = workspace; control.objectID = object.id; control.objectVisible = object.isVisible
        control.isEnabled = workspace.busyMessage == nil && !workspace.instantTransformActive && !object.hiddenByFolder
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
        // Commit a name being typed without focusing the eye or selecting its row. Only then: taking focus away from
        // the list every time made the next click in the list go to getting focus back, so it selected nothing.
        if window.firstResponder is NSTextView { window.makeFirstResponder(nil) }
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
                if event.type == .leftMouseUp { session.finish(); return false }
                return true
            }
            // The release still goes on, so nothing else in the window is left waiting for the press to end.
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
            // Views don't clip to their bounds, so visibleRect can be the whole visible list; keep it to the eye itself.
            let rect = eye.convert(eye.bounds.intersection(eye.visibleRect),to:nil)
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

