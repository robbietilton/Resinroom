import AppKit
import Combine
import simd
import ResinroomCore
import UniformTypeIdentifiers

@MainActor
final class Workspace: ObservableObject {
    @Published var objects: [SceneObject] = [] {
        didSet {
            // Every object owns its supports. New ones start from the last-used settings.
            if objects.contains(where: { $0.supports == nil }) { objects = SupportScene.materialized(objects, template: newObjectSupports) }
            syncShells()
            plateRevision = UUID(); scheduleSupportPlan(); scheduleInspections()
        }
    }
    @Published var selection: Set<UUID> = [] {
        willSet {
            if newValue != selection, NSApp?.keyWindow?.firstResponder is NSTextView { NSApp.keyWindow?.makeFirstResponder(nil) }
        }
        didSet { if selection != oldValue { transformPanel = nil; selectedStep = nil } }
    }
    // View-only settings; never change printable geometry or resin exposure.
    @Published var xrayEnabled = false
    var xrayDensity: Double { AppTheme.isLight ? 10.5 : 3.5 }
    let xrayExposure: Double = 0.25
    let xrayContrast: Double = 2.2
    let xrayInvert = false
    let xrayBlur = false
    let xrayGrain = false
    @Published var xrayObjectDensity: [UUID: Double] = [:]
    /// Display-space greys, decoded to linear light for Metal's sRGB drawable.
    func viewportColor(_ key:String) -> SIMD4<Float> {
        if AppTheme.isLight {
            let shades: [String: Float] = ["top": 0.96, "bottom": 0.84, "plate": 0.78, "grid": 0.59, "outline": 0.42]
            let value = shades[key] ?? 0.9
            let linear = value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            return SIMD4(linear, linear, linear, 1)
        }
        let fixed:[String:Float] = ["plate":0.06,"grid":0.20,"outline":0.30]
        if let x = fixed[key] {
            let v = x <= 0.04045 ? x/12.92 : pow((x+0.055)/1.055,2.4)
            return SIMD4(v,v,v,1)
        }
        // Keep the previously chosen background gradient when retiring the palette UI.
        let saved = UserDefaults.standard.dictionary(forKey:"viewportColors") as? [String:String]
        let n = UInt32(saved?[key] ?? (key == "bottom" ? "1D1D1D":"000000"),radix:16) ?? 0
        func linear(_ v:UInt32) -> Float {
            let x = Float(v)/255
            return x <= 0.04045 ? x/12.92 : pow((x+0.055)/1.055,2.4)
        }
        return SIMD4(linear((n>>16)&255),linear((n>>8)&255),linear(n&255),1)
    }
    struct PreparationSummary: Identifiable {
        let id = UUID()
        let revision: UUID
        let reorientedParts: Int
        let supportCount: Int
        let reviewCount: Int
    }
    struct Notice: Identifiable {
        let id = UUID()
        let text: String
    }
    @Published private(set) var preparationSummary: PreparationSummary?
    @Published var operationNotice: Notice?

    func dismissPreparationSummary() { preparationSummary = nil }

    func undoPreparation() {
        guard preparationSummary?.revision == plateRevision, canUndo else { return }
        undo()
        preparationSummary = nil
    }

    @Published var pendingImport: URL?
    @Published var errorMessage: String? {
        didSet { if errorMessage == nil { DispatchQueue.main.async { [weak self] in self?.advanceImportQueue() } } }
    }
    private var importQueue: [URL] = []
    private var importUnitDialogActive = false
    private var importedIDs = Set<UUID>()
    @Published var busyMessage: String?
    @Published var isDirty = false { didSet { scheduleRecovery() } }
    @Published var projectURL: URL?
    var cameraState: Camera?
    var cameraStateCommand: UUID?
    @Published var cameraCommand: CameraCommand = .init(action: .home)
    @Published var canUndo = false
    @Published var canRedo = false
    @Published var materials: [MaterialProfile] = []
    @Published var isLoadingMaterials = false
    @Published var materialLibraryError: String?
    private var attemptedMaterialLoad = false
    @Published var material: MaterialProfile? { didSet { plateRevision = UUID(); scheduleSupportPlan() } }
    @Published var inspections: [UUID: MeshInspection] = [:]
    @Published private(set) var inspectionMessages: [UUID: String] = [:]
    @Published var tab: WorkspaceTab = .prepare {
        didSet {
            if tab == .prepare { showExternalPrint = false }
            else { transformPanel = nil }
        }
    }
    @Published var showExternalPrint = false
    @Published private(set) var lastExportURL: URL?
    @Published private(set) var exportRevision = UUID()
    @Published private(set) var plateRevision = UUID()
    private var exportedPlateRevision: UUID?
    var slicePreviewIsStale: Bool { exportedPlateRevision != nil && exportedPlateRevision != plateRevision }
    private var inspectionTask: Task<Void, Never>?
    private var inspectedIDs: Set<UUID> = []

    /// Shortcut arming state only; the visible numeric panel follows the active tool and selection.
    @Published var transformPanel: TransformTool?
    @Published var instantTransformActive = false
    @Published var transformReadout: KeyboardTransform.Value?
    @Published var transformConstraint = "View"
    @Published var transformMask = SIMD3<Float>(repeating:1)
    enum PartStep { case supports, hollow, holes }
    @Published var selectedStep: PartStep? { didSet { if selectedStep != .supports { supportSettingsOpen = false } } }
    /// Supports can be selected for its edit tools without its settings panel covering the model.
    @Published var supportSettingsOpen = false
    var stepPanelVisible: Bool { selectedStep != nil && (selectedStep != .supports || supportSettingsOpen) }
    @Published var holeDiameter: Float = 3
    @Published private(set) var hollowCalculating = false
    private var shellCache: [ShellKey:Mesh?] = [:], shellTasks: [ShellKey:Task<Void,Never>] = [:]
    @Published var supportAction: SupportAction = .add { didSet { supportToolNote = nil } }
    /// Brush radius on the plate, in mm.
    @Published var supportBrushRadius: Float = 3
    /// A short message about the last click, for example why a support wasn't added.
    @Published var supportToolNote: String?
    @Published var tool: TransformTool = .move {
        didSet {
            if transformPanel != tool { transformPanel = nil }
            if !tool.editsPart { supportEditSession = nil }
            else if tool != oldValue {
                supportEditSession = .init(edits: Dictionary(uniqueKeysWithValues: objects.compactMap { o in o.supports.map { (o.id,$0.edits) } }),
                                           holes: Dictionary(uniqueKeysWithValues: objects.map { ($0.id,$0.adjustments.holes) }),
                                           undoCount: undoStates.count,wasDirty: isDirty)
            }
        }
    }
    /// What Cancel returns to: everything as it was when Edit Supports was opened.
    private struct SupportEditSession { var edits: [UUID:SupportEdits], holes: [UUID:PartAdjustments.Holes?], undoCount: Int, wasDirty: Bool }
    private var supportEditSession: SupportEditSession?
    func confirmSupportEdits() { tool = .move }
    func cancelSupportEdits() {
        guard tool.editsPart else { return }
        defer { tool = .move }
        guard let session = supportEditSession, busyMessage == nil, interactionStart == nil else { return }
        let restored = objects.map { object -> SceneObject in
            var copy = object
            if let edits = session.edits[object.id] { copy.supports?.edits = edits }
            if let holes = session.holes[object.id] { copy.adjustments.holes = holes }
            return copy
        }
        guard restored.map({ $0.supports?.edits }) != objects.map({ $0.supports?.edits })
                || restored.map(\.adjustments) != objects.map(\.adjustments) else { return }
        objects = restored
        // Nothing happened, as far as Undo is concerned.
        if undoStates.count > session.undoCount { undoStates.removeLast(undoStates.count-session.undoCount) }
        isDirty = session.wasDirty
        supportToolNote = nil
        refreshUndo()
    }
    // Supports preview: settings are saved; the plan follows the plate a moment after each change.
    /// The preset and values new objects start from. New objects always start with supports on.
    @Published var lastUsedSupportSettings: SLASupports.Settings = {
        guard let data = UserDefaults.standard.data(forKey: Workspace.lastUsedSupportsKey),
              let saved = try? JSONDecoder().decode(SLASupports.Settings.self, from: data), saved.isValid else { return .init(preset: .light) }
        return saved
    }() { didSet { UserDefaults.standard.set(try? JSONEncoder().encode(lastUsedSupportSettings), forKey: Self.lastUsedSupportsKey) } }
    /// Change the version when presets gain fields, so values saved by an older build can't read as Custom.
    private static let lastUsedSupportsKey = "lastUsedSupportSettings.v1"
    /// Above this area added in one layer, the panel suggests tilting. A provisional value until calibrated by prints.
    private var newObjectSupports: ObjectSupports { ObjectSupports(enabled: true, settings: lastUsedSupportSettings) }
    var displayObjects: [SceneObject] { SupportScene.displayObjects(visibleObjects, defaults: nil) }
    var displaySelectedObjects: [SceneObject] { displayObjects.filter { selection.contains($0.id) } }
    /// The support panel edits the selection. With several selected it shows the first and flags what differs.
    var editedSupportSettings: SLASupports.Settings { selectedObjects.first?.supports?.settings ?? lastUsedSupportSettings }
    var editedSupportsEnabled: Bool { selectedObjects.first?.supports?.enabled ?? true }
    var selectedSupportsMixed: Bool {
        let values = selectedObjects.map(\.supports)
        return values.dropFirst().contains { $0 != values.first }
    }
    func supportValueIsMixed<T: Equatable>(_ path: KeyPath<SLASupports.Settings, T>) -> Bool {
        let values = selectedObjects.compactMap { $0.supports?.settings[keyPath: path] }
        return values.dropFirst().contains { $0 != values.first }
    }
    func editSupportSettings(_ edit: (inout SLASupports.Settings) -> Void) {
        guard busyMessage == nil, interactionStart == nil, !selection.isEmpty else { return }
        var next = objects, edited: ObjectSupports?
        for i in next.indices where selection.contains(next[i].id) {
            guard var value = next[i].supports else { continue }
            edit(&value.settings); next[i].supports = value
            if edited == nil { edited = value }
        }
        guard let edited, zip(next, objects).contains(where: { $0.supports != $1.supports }) else { return }
        change { $0 = next }
        if edited.settings.isValid { lastUsedSupportSettings = edited.settings }
    }
    func setEditedSupportsEnabled(_ enabled: Bool) {
        guard busyMessage == nil, interactionStart == nil, !selection.isEmpty else { return }
        let ids = selection
        change { objects in for i in objects.indices where ids.contains(objects[i].id) { objects[i].supports?.enabled = enabled } }
    }
    // MARK: Support editing
    /// The one part the Supports tool is working on.
    var supportEditTarget: SceneObject? { selectedObjects.count == 1 ? selectedObjects.first : nil }
    func editSupports(of id: UUID, _ edit: (inout SupportEdits) -> Void) {
        guard busyMessage == nil, interactionStart == nil, let i = objects.firstIndex(where: { $0.id == id }),
              var edits = objects[i].supports?.edits else { return }
        edit(&edits)
        guard edits != objects[i].supports?.edits else { return }
        supportToolNote = nil
        change { objects in objects[i].supports?.edits = edits }
    }
    /// Deletes the support a click landed on, from whichever part it belongs to.
    func removeSupport(_ hit: SupportEditing.PillarHit) {
        guard supportPlacements.indices.contains(hit.entry) else { return }
        let ids = supportPlacements[hit.entry].plan.objectIDs
        guard let owner = SupportEditing.owner(of: hit.contact,among: visibleObjects.filter { ids.isEmpty || ids.contains($0.id) }) else { return }
        editSupports(of: owner.id) { $0.removeSupport(at: owner.local) }
        let contact = hit.contact
        showInstantly(partOf: owner.id) { try SupportEditing.removing(contact: contact,from: $0) }
    }
    func addSupport(to id: UUID, at local: SIMD3<Float>) {
        guard let object = objects.first(where: { $0.id == id }) else { return }
        editSupports(of: id) { $0.addPin(local) }
        let w = object.transform.matrix*SIMD4(local,1), contact = SIMD3(w.x,w.y,w.z)
        showInstantly(partOf: id) { try SupportEditing.adding(contact: contact,to: $0) }
    }
    /// Shows a click's result straight away; the full plan replaces it when it arrives. Clicks run in order,
    /// and both edits skip themselves when the full plan has already included them.
    private func showInstantly(partOf id: UUID, _ update: @escaping @Sendable (SupportPreviewCache.Entry) throws -> SLASupports.Plan?) {
        let earlier = instantEdit
        instantEdit = Task { [weak self] in
            await earlier?.value
            guard let self, let base = self.supportEntries.first(where: { $0.request.objects.contains { $0.id == id } }) else { return }
            let worker = Task.detached(priority: .userInitiated) { () -> SupportPreviewCache.Entry? in
                guard let plan = try update(base) else { return nil }
                return try base.replacing(plan: plan)
            }
            guard let next = try? await worker.value,
                  let i = self.supportEntries.firstIndex(where: { $0.mesh?.id == base.mesh?.id && $0.request.objects.first?.id == base.request.objects.first?.id }) else { return }
            var entries = self.supportEntries
            entries[i] = next
            self.presentSupports(entries)
        }
    }
    // MARK: Part steps
    /// Every change to a part's steps goes through here, so each is one Undo.
    func editAdjustments(of id: UUID, _ edit: (inout PartAdjustments) -> Void) {
        guard busyMessage == nil, interactionStart == nil, let i = objects.firstIndex(where: { $0.id == id }) else { return }
        var adjustments = objects[i].adjustments
        edit(&adjustments)
        guard adjustments != objects[i].adjustments else { return }
        change { objects in objects[i].adjustments = adjustments }
    }
    func addHollow() {
        guard let id = supportEditTarget?.id else { return }
        editAdjustments(of: id) { $0.hollow = .init() }
        selectedStep = .hollow
    }
    func addHoles() {
        guard let id = supportEditTarget?.id else { return }
        editAdjustments(of: id) { if $0.holes == nil { $0.holes = .init() } }
        selectedStep = .holes
        tool = .holes
    }
    /// The step the panel's delete button acts on, if the part still has it. Supports can't be deleted, only turned off.
    var deletableStep: PartStep? {
        guard let step = selectedStep, let part = supportEditTarget else { return nil }
        switch step {
        case .supports: return nil
        case .hollow: return part.adjustments.hollow == nil ? nil : step
        case .holes: return part.adjustments.holes == nil ? nil : step
        }
    }
    /// Levels keep the choices they don't define, so changing level doesn't undo them.
    static func settings(for preset: SLASupports.Settings.Preset, keeping current: SLASupports.Settings) -> SLASupports.Settings {
        var next = SLASupports.Settings(preset: preset)
        next.padBevel = current.padBevel; next.bundling = current.bundling
        return next
    }
    /// The level menu on a Supports row. It changes that part, whatever else is selected.
    func setSupportLevel(_ preset: SLASupports.Settings.Preset, on id: UUID) {
        guard busyMessage == nil, interactionStart == nil, let i = objects.firstIndex(where: { $0.id == id }), let current = objects[i].supports?.settings else { return }
        let next = Self.settings(for: preset,keeping: current)
        guard next != current else { return }
        change { objects in objects[i].supports?.settings = next }
        lastUsedSupportSettings = next
    }
    func openSupportSettings(of id: UUID) {
        selectStep(.supports,of: id)
        supportSettingsOpen = true
    }
    func rename(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, busyMessage == nil, let i = objects.firstIndex(where: { $0.id == id }), objects[i].name != name else { return }
        change { objects in objects[i].name = name }
    }
    func setVisible(_ visible: Bool, _ id: UUID) {
        guard busyMessage == nil, let i = objects.firstIndex(where: { $0.id == id }), objects[i].isVisible != visible else { return }
        change { objects in objects[i].isVisible = visible }
    }
    func setSupportsEnabled(_ enabled: Bool, on id: UUID) {
        guard busyMessage == nil, interactionStart == nil else { return }
        change { objects in for i in objects.indices where objects[i].id == id { objects[i].supports?.enabled = enabled } }
    }
    /// A part row selects the part. A step row selects its part and shows that step's settings.
    func selectPart(_ id: UUID, extend: Bool) {
        select(id,extend: extend)
        selectedStep = nil
    }
    func selectStep(_ step: PartStep, of id: UUID) {
        // Supports can be edited across several parts at once. Other steps belong to one.
        if !selection.contains(id) || (step != .supports && selection.count > 1) { selection = [id] }
        selectedStep = step
    }
    /// The panel's trash: the selected step if there is one, otherwise the selected parts.
    func deleteFromPanel() {
        if selectedStep == nil { deleteSelection() } else { deleteSelectedStep() }
    }
    var canDeleteFromPanel: Bool {
        guard busyMessage == nil else { return false }
        return selectedStep == nil ? !selection.isEmpty : deletableStep != nil
    }
    func deleteSelectedStep() {
        guard let step = deletableStep, let id = supportEditTarget?.id else { return }
        if step == .holes, tool == .holes { tool = .move }
        editAdjustments(of: id) { adjustments in
            switch step {
            case .supports: break
            case .hollow: adjustments.hollow = nil
            case .holes: adjustments.holes = nil
            }
        }
        selectedStep = nil
    }
    /// Adds a hole where the part was clicked, or removes one that was clicked on.
    func toggleHole(on id: UUID, at local: SIMD3<Float>, outward: SIMD3<Float>) {
        guard let object = objects.first(where: { $0.id == id }) else { return }
        let scale = max(object.transform.scale,1e-4), diameter = holeDiameter
        editAdjustments(of: id) { adjustments in
            var holes = adjustments.holes ?? .init()
            if let i = holes.items.firstIndex(where: { simd_distance($0.point,local)*scale < $0.diameter/2 }) { holes.items.remove(at: i) }
            else { holes.items.append(.init(point: local,axis: -outward,diameter: diameter)) }
            adjustments.holes = holes
        }
    }
    /// Hollowing is slow, so it runs in the background and its results are kept. Undo and redo come back instantly.
    private struct ShellKey: Hashable { let mesh: UUID, wall: Float }
    private func syncShells() {
        var wanted = Set<ShellKey>()
        for i in objects.indices {
            guard let wall = objects[i].shellWall else {
                if objects[i].resolvedShell != nil { objects[i].resolvedShell = nil }
                continue
            }
            if objects[i].resolvedShell?.wall == wall { continue }
            let key = ShellKey(mesh: objects[i].mesh.id,wall: wall)
            if let known = shellCache[key] { objects[i].resolvedShell = .init(wall: wall,mesh: known) }
            else { wanted.insert(key) }
        }
        for key in shellTasks.keys where !wanted.contains(key) { shellTasks[key]?.cancel(); shellTasks[key] = nil }
        for key in wanted where shellTasks[key] == nil {
            guard let mesh = objects.first(where: { $0.mesh.id == key.mesh })?.mesh else { continue }
            shellTasks[key] = Task { [weak self] in
                // A short wait, because a scale drag or a slider asks for many sizes on the way.
                try? await Task.sleep(nanoseconds: 150_000_000)
                guard !Task.isCancelled else { return }
                let worker = Task.detached(priority: .userInitiated) { try HollowShell.build(mesh,wall: key.wall,isCancelled: { Task.isCancelled }) }
                let result = await withTaskCancellationHandler { await worker.result } onCancel: { worker.cancel() }
                guard let self, !Task.isCancelled else { return }
                self.shellTasks[key] = nil
                switch result {
                case .success(let shell):
                    self.shellCache[key] = .some(shell)
                    if self.shellCache.count > 12 { self.shellCache.removeValue(forKey: self.shellCache.keys.first { $0 != key }!) }
                    self.objects = self.objects // Applies it and plans supports for the hollowed part.
                case .failure(let error):
                    if !(error is CancellationError) { self.errorMessage = error.localizedDescription }
                }
            }
        }
        hollowCalculating = !shellTasks.isEmpty
    }
    var selectionHasSupportEdits: Bool { selectedObjects.contains { $0.supports?.edits.isEmpty == false } }
    /// One undo step, however many parts are selected.
    func clearSupportEdits() {
        guard busyMessage == nil, interactionStart == nil, selectionHasSupportEdits else { return }
        let ids = selection
        supportToolNote = nil
        change { objects in for i in objects.indices where ids.contains(objects[i].id) { objects[i].supports?.edits = .init() } }
    }
    var showSupports: Bool { visibleObjects.contains { SupportScene.settings(for: $0, defaults: nil) != nil } }
    /// Transform gestures operate in displayed coordinates; persistence retains each object's own base plane.
    func previewDisplayed(_ transforms: [UUID: Transform]) {
        let lift = Double(supportPreviewLift)
        let offsets = Dictionary(uniqueKeysWithValues: visibleObjects.map { ($0.id, Float(SupportScene.lift(for: $0, defaults: nil) - lift)) })
        var converted = transforms
        for id in converted.keys { converted[id]!.position.z -= offsets[id] ?? 0 }
        preview(converted)
    }

    @Published private(set) var supportMeshes: [SupportPreviewCache.MeshInstance] = []
    /// The current plans and where they are displayed, so a click can find a support.
    @Published private(set) var supportPlacements: [SupportEditing.PlacedPlan] = []
    /// What's on screen now, which can be slightly ahead of or behind the finished plans.
    private var supportEntries: [SupportPreviewCache.Entry] = []
    private var instantEdit: Task<Void,Never>?
    private var supportCache = SupportPreviewCache()
    private var supportTask: Task<Void,Never>?
    var supportPreviewLift: Float {
        Float(SupportScene.lift(objects:objects,defaults:nil))
    }
    @Published private(set) var supportMessage: String?
    var supportPlanning: Bool { supportMessage == "Planning supports…" }
    private var supportWork: DispatchWorkItem?
    private var supportGeneration = UUID()
    private struct HistoryState {
        let objects: [SceneObject]
        let material: MaterialProfile?
    }
    private var historyState: HistoryState {
        HistoryState(objects: objects,material: material)
    }
    private var interactionStart: HistoryState?
    private var undoStates: [HistoryState] = []
    private var redoStates: [HistoryState] = []
    private var installingAutoPrepare = false
    private var installingProject = false
    private var openingProjectURL: URL?
    @Published private(set) var documentRevision = UUID()
    private var job: Task<Void, Never>?
    private var recoveryWork: DispatchWorkItem?
    private var recoveryWriting = false, recoveryPending = false
    private var generation = UUID()
    /// The single selected object, when exactly one is selected (numeric fields, mesh checks).
    var selected: SceneObject? { selection.count == 1 ? objects.first { $0.isVisible && selection.contains($0.id) } : nil }
    var visibleObjects: [SceneObject] { objects.filter(\.isVisible) }
    var selectedObjects: [SceneObject] { visibleObjects.filter { selection.contains($0.id) } }
    var selectionBounds: Bounds? {
        let boxes = displaySelectedObjects.map(\.worldBounds)
        return boxes.isEmpty ? nil : Bounds(points: boxes.flatMap { [$0.minimum, $0.maximum] })
    }
    func select(_ id: UUID?, extend: Bool = false) {
        guard let id else { if !extend { selection = [] }; return }
        if extend { if selection.contains(id) { selection.remove(id) } else { selection.insert(id) } } else { selection = [id] }
    }
    func selectAll() { selection = Set(visibleObjects.map(\.id)) }
    private func pruneSelection() {
        selection = selection.intersection(objects.map(\.id))
        if selection.isEmpty, let last = visibleObjects.last { selection = [last.id] }
    }
    private var visibilityStart: HistoryState?
    private var visibilityStroke: VisibilityStroke?
    func beginVisibilityPaint(_ id: UUID) -> Bool {
        guard busyMessage == nil,interactionStart == nil,visibilityStart == nil,
              let object = objects.first(where:{ $0.id == id }) else { return false }
        visibilityStart = historyState; visibilityStroke = VisibilityStroke(startingVisible:object.isVisible)
        paintVisibility(id)
        return true
    }
    func paintVisibility(_ id: UUID) {
        guard visibilityStroke?.visit(id) == true,let visible = visibilityStroke?.visible,
              let index = objects.firstIndex(where:{ $0.id == id }),objects[index].isVisible != visible else { return }
        objects[index].isVisible = visible
        if !visible { selection.remove(id) }
    }
    func endVisibilityPaint() {
        guard let start = visibilityStart else { return }
        visibilityStart = nil; visibilityStroke = nil
        guard zip(start.objects,objects).contains(where:{ $0.isVisible != $1.isVisible }) else { return }
        undoStates.append(start); if undoStates.count > 40 { undoStates.removeFirst() }
        redoStates.removeAll(); isDirty = true; refreshUndo()
    }
    private func mergeVisible(_ prepared: [SceneObject]) {
        let replacements = Dictionary(uniqueKeysWithValues:prepared.map { ($0.id,$0) })
        change { objects in
            for i in objects.indices { if let replacement = replacements[objects[i].id] { objects[i] = replacement } }
        }
    }
    var title: String { (projectURL?.deletingPathExtension().lastPathComponent ?? "Untitled plate") + (isDirty ? " •" : "") }

    func change(_ edit: (inout [SceneObject]) -> Void) {
        endVisibilityPaint()
        undoStates.append(historyState)
        if undoStates.count > 40 { undoStates.removeFirst() }
        redoStates.removeAll(); edit(&objects); isDirty = true; refreshUndo()
    }
    private func refreshUndo() { canUndo = !undoStates.isEmpty; canRedo = !redoStates.isEmpty }
    func undo() {
        endVisibilityPaint()
        guard busyMessage == nil, let previous = undoStates.popLast() else { return }
        redoStates.append(historyState); objects = previous.objects; material = previous.material; isDirty = true; refreshUndo()
        pruneSelection()
    }
    func redo() {
        endVisibilityPaint()
        guard busyMessage == nil, let next = redoStates.popLast() else { return }
        undoStates.append(historyState); objects = next.objects; material = next.material; isDirty = true; refreshUndo()
        pruneSelection()
    }
    func selectMaterial(_ id: String) {
        guard busyMessage == nil else { return }
        let next = materials.first { $0.id == id } ?? (material?.id == id ? material : nil)
        guard next != material else { return }
        change { _ in }; material = next
    }
    func loadMaterials() {
        guard !attemptedMaterialLoad else { return }
        attemptedMaterialLoad = true
        let workshop = URL(fileURLWithPath: "/Applications/AnycubicPhotonWorkshop.app")
        let url = workshop.appendingPathComponent("Contents/MacOS/machines/type/Anycubic Photon P1.pwsp")
        let sourceVersion = Bundle(url: workshop)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown version"
        guard FileManager.default.fileExists(atPath: url.path) else {
            materialLibraryError = "P1 material profiles are unavailable. Install Photon Workshop to make its presets available."
            return
        }
        isLoadingMaterials = true
        Task {
            defer { isLoadingMaterials = false }
            do {
                materials = try await Task.detached(priority: .userInitiated) {
                    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                    guard size <= 16*1024*1024 else { throw ModelError.invalid("Profile file exceeds 16 MB.") }
                    return try WorkshopProfiles.read(Data(contentsOf: url), version: sourceVersion)
                }.value
            } catch { materialLibraryError = "Could not read material profiles: " + error.localizedDescription }
        }
    }
    private func scheduleInspections() {
        guard !installingProject else { return }
        let ids = Set(visibleObjects.map { $0.mesh.id })
        guard ids != inspectedIDs else { return }
        inspectedIDs = ids; inspectionTask?.cancel()
        inspections = inspections.filter { ids.contains($0.key) }
        inspectionMessages = inspectionMessages.filter { ids.contains($0.key) }
        var unique: [UUID: Mesh] = [:]
        for object in visibleObjects where inspections[object.mesh.id] == nil { unique[object.mesh.id] = object.mesh }
        let meshes = Array(unique.values)
        for mesh in meshes { inspectionMessages[mesh.id] = "Checking mesh…" }
        inspectionTask = Task {
            for mesh in meshes {
                guard !Task.isCancelled else { return }
                let worker = Task.detached(priority: .utility) { try MeshInspection.inspect(mesh) }
                do {
                    let report = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                    guard !Task.isCancelled, inspectedIDs.contains(mesh.id) else { return }
                    inspections[mesh.id] = report; inspectionMessages[mesh.id] = nil
                } catch {
                    guard !Task.isCancelled else { return }
                    inspectionMessages[mesh.id] = error.localizedDescription
                }
            }
        }
    }
    func sample() {
        var object = SceneObject(name: "Calibration block", mesh: .calibrationBlock())
        object.transform.position.x = Float(objects.count)*35
        change { $0.append(object) }; selection = [object.id]; frameSelection()
    }
    func apply(_ transform: Transform) {
        guard transform.isValid else { errorMessage = "Enter finite coordinates and a positive scale between 0.0001 and 10000."; return }
        guard let id = selected?.id, let i = objects.firstIndex(where: { $0.id == id }), objects[i].transform != transform else { return }
        var next = objects
        next[i].transform = transform
        BuildPlate.raiseToPlate(&next, ids: [id])
        guard next[i].transform != objects[i].transform else { return }
        change { $0 = next }
    }
    /// Live gizmo drags update the scene directly and record a single undo step when they end.
    func beginInteraction() { interactionStart = historyState }
    /// Applies live transforms by object ID; the whole batch is skipped if any value is invalid.
    func preview(_ transforms: [UUID: Transform]) {
        guard interactionStart != nil, transforms.values.allSatisfy(\.isValid) else { return }
        for i in objects.indices { if let t = transforms[objects[i].id] { objects[i].transform = t } }
    }
    func endInteraction() {
        guard let start = interactionStart else { return }; interactionStart = nil
        let changedIDs = Set(zip(start.objects, objects).filter { $0.transform != $1.transform }.map { $1.id })
        guard !changedIDs.isEmpty else { return }
        BuildPlate.raiseToPlate(&objects, ids: Set(selectedObjects.map(\.id)).union(changedIDs))
        guard zip(start.objects, objects).contains(where: { $0.transform != $1.transform }) else { return }
        undoStates.append(start); if undoStates.count > 40 { undoStates.removeFirst() }
        redoStates.removeAll(); isDirty = true; refreshUndo()
    }
    /// Centres the selection as a group, keeping the parts' relative positions, with its lowest point on the plate.
    func resetTransform(_ tool: TransformTool) {
        guard busyMessage == nil,interactionStart == nil,!selectedObjects.isEmpty else { return }
        NSApp.keyWindow?.makeFirstResponder(nil)
        let component: TransformReset.Component = tool == .rotate ? .rotate : (tool == .scale ? .scale : .move)
        guard TransformReset.canApply(to: objects, selection: selection, component: component) else { return }
        let next = TransformReset.applying(to:objects,selection:selection,component:component)
        guard zip(objects,next).contains(where:{ $0.transform != $1.transform }) else { return }
        change { $0 = next }
    }
    func center() {
        guard let bounds = selectionBounds else { return }
        let ground = selectedObjects.map { $0.worldBounds.minimum.z }.min() ?? 0
        let shift = SIMD3(bounds.center.x, bounds.center.y, ground), ids = Set(selectedObjects.map(\.id))
        change { objects in for i in objects.indices where ids.contains(objects[i].id) { objects[i].transform.position -= shift } }
    }
    func arrange() {
        guard busyMessage == nil, !visibleObjects.isEmpty else { return }
        let snapshot = visibleObjects
        let revision = plateRevision
        let request = UUID()
        generation = request
        let radius = visibleObjects.compactMap { SupportScene.settings(for: $0, defaults: nil)?.padRadius }.max().map(Float.init) ?? 0
        let lift = supportPreviewLift
        busyMessage = "Arranging parts…"
        job = Task {
            let worker = Task.detached(priority: .userInitiated) {
                try PlateArranger.arrangeWithRotations(snapshot, spacing: 5 + 2 * radius, margin: 3 + radius, lift: lift)
            }
            do {
                let arranged = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: { worker.cancel() }
                guard !Task.isCancelled, generation == request else { return }
                guard plateRevision == revision else {
                    busyMessage = nil
                    errorMessage = "The plate changed while arranging. Run Arrange again."
                    return
                }
                let changed = zip(visibleObjects, arranged).contains {
                    simd_distance($0.transform.position, $1.transform.position) > 0.001 ||
                    abs(simd_dot($0.transform.orientation.vector, $1.transform.orientation.vector)) < 0.99999
                }
                if changed { mergeVisible(arranged) }
                busyMessage = nil
                operationNotice = Notice(text: changed ? "Arranged \(arranged.count) parts" : "Already arranged")
            } catch {
                guard generation == request else { return }
                busyMessage = nil
                if !(error is CancellationError) { errorMessage = error.localizedDescription }
            }
        }
    }
    /// Prepare a complete snapshot off the main thread and commit only after every stage succeeds.
    func autoPrepare() {
        guard busyMessage == nil, !visibleObjects.isEmpty else { return }
        // Auto-prepare deliberately replaces every visible object's settings with one new adaptive recipe.
        let snapshot = visibleObjects.map { object in var copy = object; copy.supports = nil; return copy }
        let settings = lastUsedSupportSettings, revision = plateRevision
        let thickness = material.flatMap { try? PP1Writer.LayerSettings(preset: $0).thickness } ?? 0.05
        let request = UUID(); generation = request
        busyMessage = "Auto-preparing · Finding orientations…"
        let owner = self
        job = Task {
            let worker = Task.detached(priority: .userInitiated) {
                let result = try AutoPreparer.prepare(snapshot,settings: settings,thickness: thickness,
                                                     isCancelled: { Task.isCancelled },progress: { message in
                    Task { @MainActor in
                        guard owner.generation == request, owner.busyMessage?.hasPrefix("Auto-preparing") == true else { return }
                        owner.busyMessage = "Auto-preparing · " + message
                    }
                })
                try Task.checkCancellation()
                // Each prepared object owns the chosen recipe, so its cached preview stays valid after installing.
                let prepared = result.objects.map { object in
                    var copy = object
                    copy.supports = ObjectSupports(enabled: true, settings: result.supports.settings, edits: object.supports?.edits ?? .init())
                    return copy
                }
                let entries = try SupportPreviewCache.seed(objects:prepared,plan:result.supports,thickness:thickness)
                try Task.checkCancellation()
                return (result,prepared,entries)
            }
            do {
                let (result,prepared,entries) = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                guard !Task.isCancelled, generation == request else { return }
                guard plateRevision == revision else {
                    busyMessage = nil; errorMessage = "The plate or settings changed while auto-preparing. Run it again to use those changes."; return
                }
                installingAutoPrepare = true
                supportWork?.cancel(); supportTask?.cancel(); supportGeneration = UUID()
                mergeVisible(prepared)
                lastUsedSupportSettings = result.supports.settings
                for entry in entries { supportCache.insert(entry) }
                presentSupports(entries)
                installingAutoPrepare = false
                busyMessage = nil
                let adjusted = zip(snapshot, result.objects).filter {
                    abs(simd_dot($0.transform.orientation.vector, $1.transform.orientation.vector)) < 0.99999
                }.count
                let diagnostics = result.supports.diagnostics
                let meshIssues = result.objects.filter { inspections[$0.mesh.id]?.hasEdgeIssues == true }.count
                preparationSummary = PreparationSummary(
                    revision: plateRevision, reorientedParts: adjusted,
                    supportCount: result.supports.pillars.count,
                    reviewCount: (diagnostics?.unresolvedStarts ?? 0) + (diagnostics?.unresolvedSurfaceRegions ?? 0) + meshIssues
                )
            } catch {
                guard generation == request else { return }
                busyMessage = nil
                if !(error is CancellationError) { errorMessage = error.localizedDescription }
            }
        }
    }
    func drop() {
        guard !selectedObjects.isEmpty else { return }
        let ids = Set(selectedObjects.map(\.id))
        change { objects in for i in objects.indices where ids.contains(objects[i].id) { objects[i].dropToPlate() } }
    }
    func duplicateFromKeyboard() {
        guard !(NSApp.keyWindow?.firstResponder is NSTextView) else { return }
        duplicate()
    }
    func duplicate() {
        guard busyMessage == nil, tab == .prepare, !selection.isEmpty, interactionStart == nil else { return }
        guard visibleObjects.allSatisfy({ SupportScene.settings(for: $0, defaults: nil)?.isValid != false }) else {
            errorMessage = "Fix the support settings before duplicating with support clearance."; return
        }
        let padding = visibleObjects.compactMap { SupportScene.settings(for: $0, defaults: nil)?.padRadius }.max().map(Float.init) ?? 0
        let lift = supportPreviewLift
        do {
            let copies = try SceneDuplicator.copies(of: selection,in: objects,padding: padding,lift: lift)
            guard !copies.isEmpty else { return }
            change { $0.append(contentsOf: copies) }; selection = Set(copies.map(\.id))
        } catch { errorMessage = error.localizedDescription }
    }
    func deleteFromKeyboard() {
        guard !(NSApp.keyWindow?.firstResponder is NSTextView) else { return }
        deleteSelection()
    }
    func deleteSelection() {
        guard busyMessage == nil, tab == .prepare, !selection.isEmpty, interactionStart == nil else { return }
        let ids = selection
        change { $0.removeAll { ids.contains($0.id) } }; selection = objects.last.map { [$0.id] } ?? []
    }
    func frameSelection() {
        if let bounds = selectionBounds { cameraCommand = .init(action: .frame(bounds)) }
        else { cameraCommand = .init(action: .home) }
    }
    func chooseImport() {
        guard busyMessage == nil else { return }
        let panel = NSOpenPanel(); panel.canChooseDirectories = false; panel.allowsMultipleSelection = true
        panel.allowedContentTypes = MeshImporter.supportedExtensions.compactMap { UTType(filenameExtension: $0) }
        panel.message = "Import STL, OBJ, FBX, or STEP models. FBX and STEP use their file's units."
        if panel.runModal() == .OK { requestImports(panel.urls) }
    }
    /// All model-entry routes share the same sequential queue and validation.
    func openFiles(_ urls: [URL]) {
        do {
            switch try DocumentFiles.route(urls) {
            case .project(let url): openProject(url:url)
            case .models(let urls): requestImports(urls)
            }
        } catch { errorMessage = error.localizedDescription }
    }
    func requestImports(_ urls: [URL]) {
        guard busyMessage == nil, pendingImport == nil, !importUnitDialogActive, importQueue.isEmpty else {
            errorMessage = "Finish the current operation before importing more models."; return
        }
        let files = urls.filter { $0.isFileURL && MeshImporter.supportedExtensions.contains($0.pathExtension.lowercased()) }
        guard files.count == urls.count, !files.isEmpty else {
            errorMessage = "Import local STL, OBJ, FBX, STEP, or STP files."; return
        }
        tab = .prepare; importedIDs = []; importQueue = files
        advanceImportQueue()
    }
    func skipPendingImport() {
        guard pendingImport != nil else { return }
        pendingImport = nil
    }
    func importUnitDialogDismissed() {
        importUnitDialogActive = false
        advanceImportQueue()
    }
    private func advanceImportQueue() {
        guard busyMessage == nil, pendingImport == nil, !importUnitDialogActive, errorMessage == nil, !importQueue.isEmpty else { return }
        let next = importQueue.removeFirst()
        if ["stl","obj"].contains(next.pathExtension.lowercased()) { importUnitDialogActive = true; pendingImport = next }
        else { importModel(url: next,unit: .millimeters) }
    }
    func importModel(url: URL, unit: ImportUnit) {
        pendingImport = nil; busyMessage = "Importing \(url.lastPathComponent)…"
        let revision = UUID(); generation = revision
        job = Task {
            let worker = Task.detached(priority: .userInitiated) {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                return try MeshImporter.load(url: url, unit: unit)
            }
            do {
                let mesh = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                guard !Task.isCancelled, generation == revision else { return }
                var object = SceneObject(name: url.deletingPathExtension().lastPathComponent, mesh: mesh)
                object.centerOnPlate(); change { $0.append(object) }
                importedIDs.insert(object.id); selection = importedIDs
                // Import selects the new parts without changing the current camera.
                busyMessage = nil
                advanceImportQueue()
            } catch {
                guard generation == revision else { return }
                busyMessage = nil
                if !(error is CancellationError) { errorMessage = error.localizedDescription }
                advanceImportQueue()
            }
        }
    }
    func cancelJob() {
        importQueue.removeAll(); pendingImport = nil
        generation = UUID(); exportCancel?.set(); job?.cancel(); job = nil; busyMessage = nil; openingProjectURL = nil
    }

    // MARK: Print export

    private var exportCancel: CancelFlag?
    private var exportPercent = -1

    /// A Workshop .pp1 export whose printer profile and per-layer exposure/lift settings are reused.
    func chooseTemplate() -> PP1File? {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [UTType(filenameExtension: "pp1") ?? .data]
        panel.message = "Choose a print file exported by Photon Workshop for your P1. Resinroom reuses its printer profile and resin exposure settings."
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do {
            let file = try PP1File(url: url)
            UserDefaults.standard.set(url.path, forKey: "printTemplatePath"); return file
        } catch { errorMessage = "That print file can’t be used as a template: \(error.localizedDescription)"; return nil }
    }

    func exportPrint() {
        guard busyMessage == nil, !visibleObjects.isEmpty else { return }
        var template = UserDefaults.standard.string(forKey: "printTemplatePath").flatMap { try? PP1File(url: URL(fileURLWithPath: $0)) }
        if template == nil { template = chooseTemplate() }
        guard var template else { return }
        let chosen = material
        let settings: PP1Writer.LayerSettings?
        do { settings = try chosen.map(PP1Writer.LayerSettings.init(preset:)) } catch { errorMessage = error.localizedDescription; return }
        while true {
            let path = UserDefaults.standard.string(forKey: "printTemplatePath") ?? ""
            let summary: String
            if let chosen, let s = settings {
                summary = "Material: \(chosen.label) (\(chosen.film)) — \(s.thickness.formatted()) mm layers, bottom \(s.bottomExposure.formatted()) s × \(s.bottomLayers), normal \(s.exposure.formatted()) s, lift \(s.liftHeight.formatted()) mm. Printer profile from \((path as NSString).lastPathComponent)."
            } else {
                let bottom = template.layers.first, normal = template.layers.last
                let resin = template.activeResin?.split(separator: "@").dropFirst().joined(separator: " · ") ?? "unknown resin"
                summary = "No material selected, so settings come from \((path as NSString).lastPathComponent): \(resin), \(normal.map { "\($0.thickness.formatted()) mm" } ?? "") layers, bottom \(bottom?.exposure.formatted() ?? "?") s, normal \(normal?.exposure.formatted() ?? "?") s."
            }
            let alert = NSAlert(); alert.messageText = "Export a print file"
            let unsupported = visibleObjects.filter { SupportScene.settings(for: $0, defaults: nil) == nil }.count
            let supportNote = unsupported == 0 ? "All use their own support settings."
                : "\(unsupported) without supports must rest flat on the plate; the rest use their own support settings."
            alert.informativeText = """
            \(visibleObjects.count == 1 ? "1 part" : "\(visibleObjects.count) parts"). \(supportNote)

            \(summary)

            Plate orientation is unverified until the calibration print has been checked.
            """
            alert.addButton(withTitle: "Export…"); alert.addButton(withTitle: "Cancel"); alert.addButton(withTitle: "Change Template…")
            let answer = alert.runModal()
            if answer == .alertThirdButtonReturn { if let next = chooseTemplate() { template = next }; continue }
            guard answer == .alertFirstButtonReturn else { return }
            break
        }
        let panel = NSSavePanel(); panel.allowedContentTypes = [UTType(filenameExtension: "pp1") ?? .data]
        panel.nameFieldStringValue = (projectURL?.deletingPathExtension().lastPathComponent ?? "Untitled plate") + ".pp1"
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        let snapshot = visibleObjects, cancel = CancelFlag(), revision = UUID(), file = template
        let supported = snapshot.contains { SupportScene.settings(for: $0, defaults: nil) != nil }, slicedRevision = plateRevision
        guard snapshot.allSatisfy({ SupportScene.settings(for: $0, defaults: nil)?.isValid != false }) else { errorMessage = "Some support values are out of range. Fix them in the Supports section first."; return }
        exportCancel = cancel; generation = revision; exportPercent = -1; busyMessage = "Slicing… 0%"
        job = Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    let report: @Sendable (Double) -> Void = { fraction in
                        Task { @MainActor [weak self] in self?.showExportProgress(fraction, revision: revision) }
                    }
                    let data = supported
                        ? try PlateExport.exportWithSupports(snapshot, template: file, material: chosen, settings: nil,
                                                             progress: report, isCancelled: cancel.isSet)
                        : try PlateExport.export(snapshot, template: file, material: chosen, antialias: true, progress: report, isCancelled: cancel.isSet)
                    try data.write(to: destination, options: .atomic)
                    Task { @MainActor [weak self] in if self?.generation == revision { self?.busyMessage = "Verifying print file…" } }
                    // Re-read what was written: every entry's CRC and every layer's pixel count must check out.
                    let written = try PP1File(url: destination)
                    for i in written.layers.indices { guard !cancel.isSet() else { throw CancellationError() }; _ = try written.layer(i) }
                }.value
                guard generation == revision else { return }
                busyMessage = nil; exportCancel = nil
                lastExportURL = destination; exportedPlateRevision = slicedRevision; exportRevision = UUID(); tab = .preview
            } catch {
                guard generation == revision else { return }
                busyMessage = nil; exportCancel = nil
                if !(error is CancellationError) { errorMessage = error.localizedDescription }
            }
        }
    }

    private func showExportProgress(_ fraction: Double, revision: UUID) {
        let percent = Int(fraction * 100)
        guard generation == revision, busyMessage != nil, percent != exportPercent else { return }
        exportPercent = percent; busyMessage = "Slicing… \(percent)%"
    }

    func save(asNew: Bool = false) {
        endVisibilityPaint()
        guard busyMessage == nil else { return }
        NSApp.keyWindow?.makeFirstResponder(nil)
        guard objects.allSatisfy({ $0.supports?.settings.isValid != false }) else { errorMessage = "Fix the support settings before saving the project."; return }
        var destination = asNew || projectURL?.pathExtension.lowercased() != "resin" ? nil : projectURL
        if destination == nil {
            let panel = NSSavePanel(); panel.allowedContentTypes = [UTType(exportedAs: "com.robbietilton.resinroom.project")]
            panel.nameFieldStringValue = (projectURL?.deletingPathExtension().lastPathComponent ?? "Untitled")+".resin"
            guard panel.runModal() == .OK else { return }; destination = panel.url
        }
        guard let destination else { return }
        let snapshot = Project(objects: objects, material: material)
        let thumbnailSupports = supportMeshes, thumbnailLift = supportPreviewLift, thumbnailObjects = SupportScene.displayObjects(snapshot.objects, defaults: nil)
        busyMessage = "Saving project…"
        job = Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    var project = snapshot
                    // Thumbnail failure must never prevent saving the actual project.
                    project.thumbnailPNG = try? ProjectThumbnailRenderer.render(objects: thumbnailObjects,supports: thumbnailSupports,lift: thumbnailLift)
                    try project.data().write(to: destination, options: .atomic)
                }.value
                projectURL = destination; isDirty = false; busyMessage = nil
            } catch { busyMessage = nil; errorMessage = error.localizedDescription }
        }
    }
    // MARK: Supports preview

    private func scheduleSupportPlan() {
        guard !installingAutoPrepare,!installingProject else { return }
        supportWork?.cancel(); supportTask?.cancel()
        let revision = UUID(); supportGeneration = revision
        supportCache.retain(objects:objects)
        // A part still hollowing has no final shape to plan for. This runs again as soon as it does.
        if visibleObjects.contains(where: \.hollowIsPending) { supportMessage = "Planning supports…"; return }
        guard showSupports,!visibleObjects.isEmpty else { supportEntries = []; supportMeshes = []; supportPlacements = []; supportMessage = nil; return }
        guard visibleObjects.allSatisfy({ SupportScene.settings(for: $0, defaults: nil)?.isValid != false }) else { supportEntries = []; supportMeshes = []; supportPlacements = []; supportMessage = "Some support values are out of range."; return }
        let thickness = material.flatMap { try? PP1Writer.LayerSettings(preset:$0).thickness } ?? 0.05
        let requests = SupportPreviewCache.requests(objects:visibleObjects,settings:lastUsedSupportSettings,thickness:thickness)
        // Publish cached groups synchronously; visibility never blanks unaffected support meshes.
        presentSupports(shownEntries(requests))
        let missing = requests.filter { supportCache.entry(for:$0) == nil }
        guard !missing.isEmpty else { return }
        // A hand edit starts at once. Other changes wait a moment, in case more follow straight away.
        let handEditOnly = missing.allSatisfy { request in supportEntries.contains { SupportPreviewCache.carried($0,to:request) != nil } }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.planSupports(revision,requests:requests,missing:missing) }
        }
        supportWork = work
        DispatchQueue.main.asyncAfter(deadline:.now()+(handEditOnly ? 0:0.08),execute:work)
    }
    private func planSupports(_ revision: UUID,requests:[SupportPreviewCache.Request],missing:[SupportPreviewCache.Request]) {
        supportMessage = "Planning supports…"
        supportTask = Task {
            do {
                for request in missing {
                    try Task.checkCancellation()
                    let worker = Task.detached(priority:.userInitiated) {
                        try SupportPreviewCache.build(request,isCancelled:{ Task.isCancelled })
                    }
                    let entry = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                    guard supportGeneration == revision,!Task.isCancelled else { return }
                    supportCache.insert(entry)
                    presentSupports(shownEntries(requests))
                }
            } catch {
                guard supportGeneration == revision,!Task.isCancelled else { return }
                // Keep unaffected cached groups on a failure rather than clearing the entire plate.
                supportMessage = error.localizedDescription
            }
        }
    }
    /// Finished plans, or for a group that's only waiting on a hand edit, what's already showing.
    private func shownEntries(_ requests:[SupportPreviewCache.Request]) -> [SupportPreviewCache.Entry] {
        let current = supportEntries
        return requests.compactMap { request in
            supportCache.entry(for:request) ?? current.lazy.compactMap { SupportPreviewCache.carried($0,to:request) }.first
        }
    }
    private func presentSupports(_ entries:[SupportPreviewCache.Entry]) {
        supportEntries = entries
        let commonLift = Double(supportPreviewLift)
        supportMeshes = entries.compactMap { entry in
            entry.mesh.map { SupportPreviewCache.MeshInstance(mesh: $0, translation: entry.translation + SIMD3(0, 0, Float(entry.plan.lift - commonLift))) }
        }
        supportPlacements = entries.map { entry in
            .init(plan: entry.plan,storedTranslation: entry.translation,
                  displayTranslation: entry.translation + SIMD3(0, 0, Float(entry.plan.lift - commonLift)))
        }
        supportMessage = nil
    }
    /// The numbers and warnings for what's selected, from whatever is on screen now.
    var selectedSupportReport: SupportReport? { SupportReport.make(parts: selection,entries: supportEntries) }

    // MARK: Crash recovery

    /// Unsaved plates are snapshotted a few seconds after each change, outside Dropbox, and offered back on launch.
    static let recoveryURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Resinroom/Recovery/unsaved-plate.resinroom")
    }()

    private func scheduleRecovery() {
        recoveryWork?.cancel()
        guard isDirty else { clearRecovery(); return }
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.writeRecovery() } }
        recoveryWork = work
        // Wait for a pause in editing; big plates (≈0.25 s and 60 MB per million triangles) wait longer.
        let triangles = objects.reduce(0) { $0 + $1.mesh.triangleCount }
        DispatchQueue.main.asyncAfter(deadline: .now() + max(4, Double(triangles) / 200_000), execute: work)
    }

    private func writeRecovery() {
        guard isDirty, !objects.isEmpty, objects.allSatisfy({ $0.supports?.settings.isValid != false }) else { return }
        guard !recoveryWriting else { recoveryPending = true; return }
        recoveryWriting = true
        let snapshot = Project(objects: objects, material: material), url = Self.recoveryURL
        Task {
            try? await Task.detached(priority: .utility) {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try snapshot.data().write(to: url, options: .atomic)
            }.value
            recoveryWriting = false
            // A save or discard that happened during the write wins; otherwise catch up with newer edits.
            if !isDirty { clearRecovery() } else if recoveryPending { recoveryPending = false; writeRecovery() }
        }
    }

    func clearRecovery() {
        recoveryWork?.cancel(); recoveryWork = nil; recoveryPending = false
        try? FileManager.default.removeItem(at: Self.recoveryURL)
    }

    func offerRecovery() {
        let url = Self.recoveryURL
        guard busyMessage == nil,pendingImport == nil,importQueue.isEmpty,objects.isEmpty, let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
              let size = values.fileSize, size > 0 else { return }
        let alert = NSAlert(); alert.messageText = "Recover your unsaved plate?"
        let when = values.contentModificationDate?.formatted(date: .abbreviated, time: .shortened) ?? "earlier"
        alert.informativeText = "Resinroom didn’t quit normally. An unsaved plate from \(when) can be restored."
        alert.addButton(withTitle: "Restore"); alert.addButton(withTitle: "Discard")
        guard alert.runModal() == .alertFirstButtonReturn else { clearRecovery(); return }
        guard size <= 512*1024*1024 else { errorMessage = "The recovered plate is too large to open."; return }
        busyMessage = "Restoring plate…"
        job = Task {
            do {
                let project = try await Task.detached(priority: .userInitiated) { try Project.read(Data(contentsOf: url)) }.value
                objects = project.objects; material = project.material
                selection = objects.first.map { [$0.id] } ?? []; projectURL = nil
                undoStates.removeAll(); redoStates.removeAll(); refreshUndo(); busyMessage = nil; isDirty = true
                cameraCommand = .init(action: .home)
            } catch { busyMessage = nil; errorMessage = "The recovered plate couldn’t be read: \(error.localizedDescription)" }
        }
    }

    func confirmDiscard() -> Bool {
        guard !isDirty else {
            let alert = NSAlert(); alert.messageText = "Discard unsaved changes?"
            alert.informativeText = "Save your project first if you want to keep this plate."
            alert.addButton(withTitle: "Cancel"); alert.addButton(withTitle: "Discard Changes")
            return alert.runModal() == .alertSecondButtonReturn
        }
        return true
    }
    func openProject() {
        guard busyMessage == nil,pendingImport == nil,!importUnitDialogActive,importQueue.isEmpty else { return }
        let panel = NSOpenPanel(); panel.allowedContentTypes = [UTType(exportedAs: "com.robbietilton.resinroom.project")]
        guard panel.runModal() == .OK,let url = panel.url else { return }
        openProject(url:url)
    }
    /// Avoid nested app-modal loops while handling Finder/Dock open Apple events.
    private func confirmDiscardForOpening() async -> Bool {
        guard isDirty else { return true }
        guard let window = NSApp.mainWindow ?? NSApp.keyWindow else {
            errorMessage = "Bring the Resinroom window forward before opening another project."
            return false
        }
        let alert = NSAlert(); alert.messageText = "Discard unsaved changes?"
        alert.informativeText = "Save your project first if you want to keep this plate."
        alert.addButton(withTitle: "Cancel"); alert.addButton(withTitle: "Discard Changes")
        return await withCheckedContinuation { continuation in
            alert.beginSheetModal(for:window) { response in
                continuation.resume(returning:response == .alertSecondButtonReturn)
            }
        }
    }
    func openProject(url: URL) {
        // Some external callers can deliver the same open request more than once.
        guard openingProjectURL?.standardizedFileURL != url.standardizedFileURL else { return }
        guard busyMessage == nil,pendingImport == nil,!importUnitDialogActive,importQueue.isEmpty,interactionStart == nil else {
            errorMessage = "Finish the current operation before opening a project."; return
        }
        NSApp.keyWindow?.makeFirstResponder(nil)
        let revision = UUID(); generation = revision
        openingProjectURL = url; busyMessage = "Opening project…"
        job = Task {
            guard !Task.isCancelled,generation == revision else { return }
            guard await confirmDiscardForOpening(),!Task.isCancelled,generation == revision else {
                if generation == revision { busyMessage = nil; openingProjectURL = nil }
                return
            }
            do {
                let worker = Task.detached(priority: .userInitiated) {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                    guard size <= 512*1024*1024 else { throw ModelError.invalid("This prototype opens projects up to 512 MB.") }
                    return try Project.read(Data(contentsOf: url))
                }
                let project = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                guard !Task.isCancelled,generation == revision else { return }
                installProject(project,url:url)
                busyMessage = nil; openingProjectURL = nil
            } catch {
                guard generation == revision else { return }
                busyMessage = nil; openingProjectURL = nil
                if !(error is CancellationError) { errorMessage = error.localizedDescription }
            }
        }
    }
    private func installProject(_ project: Project,url: URL) {
        // Publish a coherent document, then launch each derived job once with its saved settings.
        supportWork?.cancel(); supportTask?.cancel(); supportGeneration = UUID()
        inspectionTask?.cancel()
        installingProject = true
        supportCache = SupportPreviewCache(); supportMeshes = []; supportMessage = nil
        inspections = [:]; inspectionMessages = [:]; inspectedIDs = []
        objects = project.objects; material = project.material
        tab = .prepare; showExternalPrint = false; transformPanel = nil
        selection = objects.first(where: \.isVisible).map { [$0.id] } ?? []
        projectURL = url; isDirty = false
        undoStates.removeAll(); redoStates.removeAll(); refreshUndo()
        cameraCommand = .init(action: .home)
        // A new document owns a fresh viewport/cache, even if it reuses saved mesh IDs.
        documentRevision = UUID()
        installingProject = false
        scheduleSupportPlan(); scheduleInspections()
    }

}

/// What a click or drag does while the Supports tool is active.
enum SupportAction: String, CaseIterable, Identifiable {
    case add = "Add support", remove = "Remove support", paintMore = "Paint more supports", paintNone = "Paint no supports"
    var id: String { rawValue }
    var isBrush: Bool { self == .paintMore || self == .paintNone }
    var adds: Bool { self == .add || self == .paintMore }
    var paint: SupportEdits.PaintKind? {
        switch self { case .paintMore: .moreSupports; case .paintNone: .noSupports; default: nil }
    }
    var hint: String {
        switch self {
        case .add: "Click to add a support"
        case .remove: "Click a support to delete it."
        case .paintMore: "Drag over an area to get more supports there. Hold ⇧ to erase."
        case .paintNone: "Drag over an area to keep supports off it. Hold ⇧ to erase."
        }
    }
}

enum TransformTool: String, CaseIterable, Identifiable {
    // Select is a renderer-only sentinel for slice preview; it is never an available workspace tool.
    case select = "Select", move = "Move", rotate = "Rotate", scale = "Scale", supports = "Supports", holes = "Holes"
    static var allCases: [TransformTool] { [.move,.rotate,.scale] }
    /// Move, Rotate and Scale act through the gizmo and the transform keys. The others don't.
    var isTransform: Bool { self == .move || self == .rotate || self == .scale }
    /// Tools that change what's printed by clicking the part, with OK and Cancel.
    var editsPart: Bool { self == .supports || self == .holes }
    var shortcutAction: ShortcutAction { switch self { case .select,.move,.supports,.holes: .move; case .rotate: .rotate; case .scale: .scale } }
    var id: String { rawValue }
    var symbol: String { switch self { case .supports: "pin"; case .holes: "circle.dashed"; case .select: "cursorarrow"; case .move: "arrow.up.and.down.and.arrow.left.and.right"; case .rotate: "arrow.triangle.2.circlepath"; case .scale: "arrow.up.left.and.arrow.down.right" } }
    func cycled(backward: Bool = false) -> TransformTool {
        let tools = Self.allCases
        guard let index = tools.firstIndex(of:self) else { return .move }
        return tools[(index+(backward ? tools.count-1 : 1)) % tools.count]
    }
}

final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func set() { lock.lock(); value = true; lock.unlock() }
    @Sendable func isSet() -> Bool { lock.lock(); defer { lock.unlock() }; return value }
}

struct CameraCommand {
    enum Action { case home, frame(Bounds), front, right, top, toggleProjection, face(ViewCube.Face) }
    var id = UUID()
    var action: Action
}


enum WorkspaceTab: String, CaseIterable, Identifiable {
    case prepare = "Prepare", preview = "Preview", device = "Monitor"
    var id: String { rawValue }
}
