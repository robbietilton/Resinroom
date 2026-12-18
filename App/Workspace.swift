import AppKit
import Combine
import simd
import ResinroomCore
import UniformTypeIdentifiers

/// How supports show while editing them: as they are, faint so the part shows through, faint with a dot where each
/// touches the part, or just the dots, so nothing stands between you and the surface.
enum SupportEditView: String, CaseIterable, Identifiable {
    case solid, seeThrough, seeThroughDots, dots
    static let key = "supportEditView"
    var id: String { rawValue }
    var title: String {
        switch self { case .solid: "Solid"; case .seeThrough: "See-through"; case .seeThroughDots: "See-through with dots"; case .dots: "Dots" }
    }
    var symbol: String {
        switch self { case .solid: "cylinder.fill"; case .seeThrough, .seeThroughDots: "cylinder"; case .dots: "circle.grid.2x2.fill" }
    }
    var showsDots: Bool { self == .dots || self == .seeThroughDots }
}

/// The Import and Open dialogs, made once and reused. Making the first one takes about a second (later ones a fifth of
/// that), so both are made shortly after launch (`warmUp`) and a click opens them straight away.
@MainActor
enum OpenPanels {
    static let models: NSOpenPanel = {
        let panel = NSOpenPanel(); panel.canChooseDirectories = false; panel.allowsMultipleSelection = true
        panel.allowedContentTypes = MeshImporter.supportedExtensions.compactMap { UTType(filenameExtension: $0) }
        panel.message = "Import STL, OBJ, FBX, or STEP models. FBX and STEP use their file's units."
        return panel
    }()
    static let project: NSOpenPanel = {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [UTType(exportedAs: "com.robbietilton.resinroom.project")]
        return panel
    }()
    static func warmUp() { _ = models; _ = project }
}

// A canceled dense build can still be finishing a parallel geometry pass. Keep
// its successor off the main actor, and avoid holding two full workspaces at once.
private actor SupportPreviewWorker {
    func build(_ request: SupportPreviewCache.Request, dragging: Bool) throws -> SupportPreviewCache.Entry {
        try Task.checkCancellation()
        return try SupportPreviewCache.build(request, includeCups: !dragging, validate: !dragging,
                                             buildFullMesh: false, isCancelled: { Task.isCancelled })
    }
}

@MainActor
final class Workspace: ObservableObject {
    @Published var objects: [SceneObject] = [] {
        didSet {
            // Each newly imported object starts with its own supports: the preset and structure last chosen.
            if objects.contains(where: { $0.supports == nil }) { objects = SupportScene.materialized(objects, template: newObjectSupports) }
            syncShells()
            if oldValue.count != objects.count || zip(oldValue, objects).contains(where: { $0.transform != $1.transform }) { cutMoved = true }
            plateRevision = UUID(); scheduleSupportPlan(); scheduleInspections()
        }
    }
    @Published var selection: Set<UUID> = [] {
        willSet {
            if newValue != selection, NSApp?.keyWindow?.firstResponder is NSTextView { NSApp.keyWindow?.makeFirstResponder(nil) }
        }
        didSet {
            if selection != oldValue { transformPanel = nil; selectedStep = nil }
            if !selectingFolders { selectedFolders = [] }
        }
    }
    /// Folders picked in the objects list (their parts are selected with them). Deleting takes the folder too.
    @Published private(set) var selectedFolders: Set<UUID> = []
    private var selectingFolders = false
    // View-only settings; never change printable geometry or resin exposure.
    @Published var xrayEnabled = false
    var xrayDensity: Double { AppTheme.isLight ? 10.5 : 3.5 }
    /// Parts in X-ray: each wall's glow (brightest edge-on) plus a share of the soft thickness shading.
    var xrayPartSurface: Double { AppTheme.isLight ? 1.0 : 2.0 }
    let xrayPartFill = 0.4
    let xrayExposure: Double = 0.25
    let xrayContrast: Double = 2.2
    let xrayInvert = false
    let xrayBlur = false
    let xrayGrain = false
    @Published var xrayObjectDensity: [UUID: Double] = [:]
    /// The 3D view's colours for the current mode, worked out when the mode changes, not while drawing.
    func viewportColor(_ key:String) -> SIMD4<Float> { AppTheme.viewportPalette[key] ?? SIMD4(0,0,0,1) }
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
        var seconds = 2.5
    }
    @Published private(set) var preparationSummary: PreparationSummary?
    @Published var operationNotice: Notice?

    func dismissPreparationSummary() { preparationSummary = nil }

    @Published var pendingImport: URL?
    @Published var errorMessage: String? {
        didSet { if errorMessage == nil { DispatchQueue.main.async { [weak self] in self?.advanceImportQueue() } } }
    }
    private var importQueue: [URL] = []
    private var importUnitDialogActive = false
    private var importedIDs = Set<UUID>()
    @Published var busyMessage: String?
    /// Non-blocking save progress shown in the bottom toast without disabling or hiding workspace controls.
    @Published var savingMessage: String?
    var isSaving: Bool { saveTask != nil }
    private var saveTask: Task<Void, Never>?
    private var dirtyRevision = 0
    /// How far the current model import has got, 0 to 1; nil while it can't tell (STEP).
    @Published private(set) var importProgress: Double?
    @Published var isDirty = false { didSet { if isDirty { dirtyRevision += 1 }; scheduleRecovery() } }
    @Published var projectURL: URL?
    /// File › Open Recent: projects opened or saved lately, newest first (kept by macOS, also in the Dock menu).
    @Published private(set) var recentProjects: [URL] = Workspace.currentRecents()
    var cameraState: Camera?
    var cameraStateCommand: UUID?
    @Published var cameraCommand: CameraCommand = .init(action: .home)
    @Published var canUndo = false
    @Published var canRedo = false
    @Published var materials: [MaterialProfile] = []
    private let lastResinKey = "lastResin"
    /// Temporary, for the debug switcher: back to no resin. The remembered one still returns on the next launch.
    func clearResinForDebug() { material = nil }
    @Published var isLoadingMaterials = false
    @Published var materialLibraryError: String?
    @Published var material: MaterialProfile? { didSet { plateRevision = UUID(); scheduleSupportPlan() } }
    /// Bumped to open the header's resin picker, from Send when no resin is chosen.
    @Published var resinPickerRequest = 0
    /// Counts models brought in, so layer view can close to show them.
    @Published private(set) var importCount = 0
    @Published var inspections: [UUID: MeshInspection] = [:]
    @Published private(set) var inspectionMessages: [UUID: String] = [:]
    /// Prepare is showing an opened print file, read-only, instead of the plate.
    @Published var showExternalPrint = false
    @Published private(set) var plateRevision = UUID()
    private var inspectionTask: Task<Void, Never>?
    private var inspectedIDs: Set<UUID> = []

    /// Shortcut arming state only; the visible numeric panel follows the active tool and selection.
    @Published var transformPanel: TransformTool?
    @Published var instantTransformActive = false
    @Published var transformReadout: KeyboardTransform.Value?
    @Published var transformConstraint = "View"
    @Published var transformMask = SIMD3<Float>(repeating:1)
    enum PartStep { case hollow, holes }
    @Published var selectedStep: PartStep?
    /// Bumped when supports are added from the object menu, so the Supports panel opens like Hollow's and Holes' do.
    @Published var supportsPanelRequest = 0
    @Published var holeDiameter: Float = 3
    @Published private(set) var hollowCalculating = false
    private var shellCache: [ShellKey:Mesh?] = [:], shellTasks: [ShellKey:Task<Void,Never>] = [:]
    @Published var supportAction: SupportAction = .add { didSet { supportToolNote = nil } }
    /// How supports show while editing them (Supports tool › View). Remembered between launches.
    @Published var supportEditView: SupportEditView = SupportEditView(rawValue: UserDefaults.standard.string(forKey: SupportEditView.key) ?? "")
        ?? .seeThroughDots { didSet { UserDefaults.standard.set(supportEditView.rawValue, forKey: SupportEditView.key) } }
    /// Brush radius on the plate, in mm.
    @Published var supportBrushRadius: Float = 3
    /// A short message about the last click, for example why a support wasn't added.
    @Published var supportToolNote: String?
    /// Entering the slice view puts the move/rotate/scale gizmo away so the issue dots and the cut stay clear.
    /// Picking a transform tool again (toolbar or key) brings it back; leaving the slice view does too.
    @Published var transformHidden = false
    /// The toolbar's axes switch: the gizmo follows the selected part's own axes (Local) or the plate's (Global, the
    /// default for a new install, so its arrows match the X/Y/Z boxes). Only the gizmo: the boxes stay in plate
    /// coordinates either way. The last choice is remembered.
    @Published var gizmoLocal = UserDefaults.standard.object(forKey: "gizmoLocal") as? Bool ?? false {
        didSet { UserDefaults.standard.set(gizmoLocal, forKey: "gizmoLocal") }
    }
    /// Parts were moved, added or removed since the last slice; the cut view draws its cut faces from the parts until
    /// the plate has been sliced again (WorkspaceView clears it).
    @Published var cutMoved = false
    @Published var tool: TransformTool = .move {
        didSet {
            transformHidden = false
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
    /// The latest valid support settings used as a starting point for Auto-Prepare.
    @Published var lastUsedSupportSettings: SLASupports.Settings = {
        guard let data = UserDefaults.standard.data(forKey: Workspace.lastUsedSupportsKey),
              let saved = try? JSONDecoder().decode(SLASupports.Settings.self, from: data), saved.isValid else { return .init(preset: .light) }
        return saved
    }() { didSet { UserDefaults.standard.set(try? JSONEncoder().encode(lastUsedSupportSettings), forKey: Self.lastUsedSupportsKey) } }
    /// Change the version when presets gain fields, so values saved by an older build can't read as Custom.
    private static let lastUsedSupportsKey = "lastUsedSupportSettings.v1"
    /// New parts, in this project or the next, start with the preset last chosen. Saved only while the
    /// preset is a named one (not Custom), so a one-off tweak doesn't become everyone's starting point.
    private static let newPartSupportsKey = "newPartSupports.v1"
    private var newObjectSupports: ObjectSupports {
        ObjectSupports(enabled: true, settings: Self.newPartSettings())
    }
    static func newPartSettings(_ defaults: UserDefaults = .standard) -> SLASupports.Settings {
        let saved = defaults.dictionary(forKey: newPartSupportsKey) as? [String: String] ?? [:]
        return SLASupports.Settings(preset: saved["preset"].flatMap(SLASupports.Settings.Preset.init(rawValue:)) ?? .light)
    }
    static func rememberForNewParts(_ settings: SLASupports.Settings, _ defaults: UserDefaults = .standard) {
        guard let preset = settings.preset else { return }
        defaults.set(["preset": preset.rawValue], forKey: newPartSupportsKey)
    }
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
        Self.rememberForNewParts(edited.settings)
    }
    func rename(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, busyMessage == nil, let i = objects.firstIndex(where: { $0.id == id }), objects[i].name != name else { return }
        change { objects in objects[i].name = name }
    }
    /// A part's own eye. In a hidden folder it stays hidden until the folder shows again.
    func setVisible(_ visible: Bool, _ id: UUID) {
        guard busyMessage == nil, let i = objects.firstIndex(where: { $0.id == id }), objects[i].ownVisible != visible else { return }
        change { objects in objects[i].ownVisible = visible }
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
                  let i = self.supportEntries.firstIndex(where: { $0.rodsID == base.rodsID && $0.request.objects.first?.id == base.request.objects.first?.id }) else { return }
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
    /// Changes every selected part's hollow or hole settings as one undo step, like the Supports settings.
    func editSelectedAdjustments(_ edit: (inout PartAdjustments) -> Void) {
        guard busyMessage == nil, interactionStart == nil, !selection.isEmpty else { return }
        let ids = Set(selectedObjects.map(\.id))
        var next = objects
        for i in next.indices where ids.contains(next[i].id) { edit(&next[i].adjustments) }
        guard zip(next, objects).contains(where: { $0.adjustments != $1.adjustments }) else { return }
        change { $0 = next }
    }
    func addHollow() {
        editSelectedAdjustments {
            var hollow = $0.hollow ?? .init()
            hollow.enabled = true
            $0.hollow = hollow
        }
        if selectedObjects.contains(where: { $0.adjustments.hollow?.enabled == true }) { selectedStep = .hollow }
    }
    func addHoles() {
        editSelectedAdjustments {
            var holes = $0.holes ?? .init()
            holes.enabled = true
            $0.holes = holes
        }
        guard selectedObjects.contains(where: { $0.adjustments.holes?.enabled == true }) else { return }
        selectedStep = .holes
        // Placing holes works on one part at a time, like editing supports.
        if supportEditTarget != nil { tool = .holes }
    }
    /// Adds a hole where the part was clicked, or removes one that was clicked on.
    func toggleHole(on id: UUID, at local: SIMD3<Float>, outward: SIMD3<Float>) {
        guard tool == .holes, let object = supportEditTarget, object.id == id,
              let active = object.adjustments.holes, active.enabled else { return }
        let scale = max(object.transform.scale,1e-4), diameter = holeDiameter
        editAdjustments(of: id) { adjustments in
            var holes = active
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
    var selectionHasSupportEdits: Bool { selectedObjects.contains { $0.supports?.edits.hasUserChanges == true } }
    /// One undo step, however many parts are selected.
    func clearSupportEdits() {
        guard busyMessage == nil, interactionStart == nil, selectionHasSupportEdits else { return }
        let ids = selection
        supportToolNote = nil
        change { objects in
            for i in objects.indices where ids.contains(objects[i].id) {
                var cleared = SupportEdits() // The app's own island fixes stay.
                cleared.fixes = objects[i].supports?.edits.fixes ?? []; cleared.fixedFor = objects[i].supports?.edits.fixedFor ?? []
                objects[i].supports?.edits = cleared
            }
        }
    }
    /// The full-resolution layer check found pieces starting in mid-air at `points` (plate coordinates): put a support
    /// under each, as the planner would have if its grid had seen them. Not an undo step: it's part of planning. Where
    /// it can't (nothing to hold, or the user deleted a support there), the warning stays.
    func fixIslands(_ points: [SIMD3<Float>]) {
        guard !points.isEmpty, busyMessage == nil, interactionStart == nil else { return }
        let revision = plateRevision
        let candidates = visibleObjects.filter { $0.supports?.enabled == true }
        Task {
            let found = await Task.detached(priority: .utility) { () -> [(UUID, SIMD3<Float>)] in
                points.compactMap { point in
                    // The part the piece belongs to: the one whose box holds it, nearest centre first.
                    func holds(_ object: SceneObject) -> Bool {
                        let b = object.worldBounds, margin = SIMD3<Float>(repeating: 0.5)
                        let low = b.minimum - margin, high = b.maximum + margin
                        return (0..<3).allSatisfy { point[$0] >= low[$0] && point[$0] <= high[$0] }
                    }
                    func distance(_ object: SceneObject) -> Float { simd_distance(object.worldBounds.center, point) }
                    let owners = candidates.filter(holds).sorted { distance($0) < distance($1) }
                    for owner in owners { if let local = SupportEditing.islandFix(owner, at: point) { return (owner.id, local) } }
                    return nil
                }
            }.value
            guard plateRevision == revision, busyMessage == nil, interactionStart == nil, !found.isEmpty else { return }
            var next = objects, added = false
            for (id, local) in found {
                guard let i = next.firstIndex(where: { $0.id == id }), next[i].supports != nil else { continue }
                let matrix = next[i].transform.matrix
                if next[i].supports!.edits.addFix(local, partMatrix: matrix) { added = true }
            }
            guard added else { return }
            objects = next; isDirty = true
        }
    }
    var showSupports: Bool { visibleObjects.contains { SupportScene.settings(for: $0, defaults: nil) != nil } }
    /// Transform gestures operate in displayed coordinates; persistence retains each object's own base plane.
    /// `restOnPlate`: for a turn or a resize, the parts rest on the plate as they will on release (lifted out of it, and
    /// brought back down if they were standing on it), so they never dip red into the plate mid-gesture.
    func previewDisplayed(_ transforms: [UUID: Transform], restOnPlate: Bool = false) {
        let lift = Double(supportPreviewLift)
        let offsets = Dictionary(uniqueKeysWithValues: visibleObjects.map { ($0.id, Float(SupportScene.lift(for: $0, defaults: nil) - lift)) })
        var converted = transforms
        for id in converted.keys { converted[id]!.position.z -= offsets[id] ?? 0 }
        preview(converted, restOnPlate: restOnPlate)
    }

    @Published private(set) var supportMeshes: [SupportPreviewCache.MeshInstance] = []
    /// The current plans and where they are displayed, so a click can find a support.
    @Published private(set) var supportPlacements: [SupportEditing.PlacedPlan] = []
    @Published private(set) var supportEstimateRevision: UUID?
    /// What's on screen now, which can be slightly ahead of or behind the finished plans.
    private(set) var supportEntries: [SupportPreviewCache.Entry] = []
    /// Whether the supports shown are worked out for the plate as it is now.
    var supportsCurrent: Bool { supportEstimateRevision == plateRevision }
    /// The supports shown in Prepare, where they stand now, as one plan for slicing. Nil when they aren't current or
    /// aren't shown, and the slice plans its own.
    var currentSupportPlan: SLASupports.Plan? {
        guard showSupports, supportsCurrent, !supportEntries.isEmpty, onPlateObjects.count == visibleObjects.count else { return nil }
        let plans = supportEntries.map { $0.plan.placed(by: $0.placement) }
        return try? SLASupports.combined(plans, lift: SupportScene.lift(objects: visibleObjects, defaults: nil))
    }
    private var instantEdit: Task<Void,Never>?
    private var supportCache = SupportPreviewCache()
    private let supportWorker = SupportPreviewWorker()
    private var supportTask: Task<Void,Never>?
    var supportPreviewLift: Float {
        Float(SupportScene.lift(objects:objects,defaults:nil))
    }
    @Published private(set) var supportMessage: String?
    var supportPlanning: Bool { supportMessage == "Planning supports…" }
    /// Why supports couldn't be planned. Mid-drag a part can pass through the plate, so that doesn't count until it's let go.
    var supportProblem: String? { supportPlanning || interactionStart != nil ? nil : supportMessage }
    private var supportWork: DispatchWorkItem?
    private var supportGeneration = UUID()
    private var supportNeedsSettle = false
    private struct HistoryState {
        let objects: [SceneObject]
        let material: MaterialProfile?
        let folders: [ObjectFolder]
        let order: [UUID]
    }
    private var historyState: HistoryState {
        HistoryState(objects: objects,material: material,folders: folders,order: listOrder)
    }
    /// The objects list's folders (see `ObjectFolder`). Which parts are in each is on the parts.
    @Published private(set) var folders: [ObjectFolder] = []
    /// The list's top-level order: folders, and parts in no folder (see `ObjectList`).
    @Published private(set) var listOrder: [UUID] = []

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
    /// What gets sliced. A part even partly off the plate is left out rather than cut at the edge.
    var onPlateObjects: [SceneObject] { visibleObjects.filter(Self.isOnPlate) }
    /// Its top, supports included, is above the printer's build height.
    static func isTooTall(_ object: SceneObject) -> Bool {
        var physical = object; physical.transform.position.z += Float(SupportScene.lift(for: object, defaults: nil))
        return physical.worldBounds.maximum.z > BuildPlate.size.z + 0.01
    }
    static func isOnPlate(_ object: SceneObject) -> Bool {
        var physical = object; physical.transform.position.z += Float(SupportScene.lift(for: object, defaults: nil))
        return BuildPlate.contains(physical.worldBounds)
    }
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
              let object = objects.first(where:{ $0.id == id }),!object.hiddenByFolder else { return false }
        visibilityStart = historyState; visibilityStroke = VisibilityStroke(startingVisible:object.ownVisible)
        paintVisibility(id)
        return true
    }
    func paintVisibility(_ id: UUID) {
        guard visibilityStroke?.visit(id) == true,let visible = visibilityStroke?.visible,
              let index = objects.firstIndex(where:{ $0.id == id }),!objects[index].hiddenByFolder,
              objects[index].ownVisible != visible else { return }
        objects[index].ownVisible = visible
        if !objects[index].isVisible { selection.remove(id) }
    }
    func endVisibilityPaint() {
        guard let start = visibilityStart else { return }
        visibilityStart = nil; visibilityStroke = nil
        guard zip(start.objects,objects).contains(where:{ $0.ownVisible != $1.ownVisible }) else { return }
        record(start)
        redoStates.removeAll(); isDirty = true; refreshUndo()
    }
    private func mergeVisible(_ prepared: [SceneObject]) {
        let replacements = Dictionary(uniqueKeysWithValues:prepared.map { ($0.id,$0) })
        change { objects in
            for i in objects.indices { if let replacement = replacements[objects[i].id] { objects[i] = replacement } }
        }
    }
    var title: String { (projectURL?.deletingPathExtension().lastPathComponent ?? "Untitled plate") + (isDirty ? " •" : "") }

    /// Adds an undo step. History starts with the first part on a new plate: the empty plate it started from isn't a
    /// step, so Undo never goes back to the start screen. (Opening a project starts a fresh history too.)
    private func record(_ state: HistoryState) {
        guard !(undoStates.isEmpty && state.objects.isEmpty && state.folders.isEmpty) else { return }
        undoStates.append(state); if undoStates.count > 40 { undoStates.removeFirst() }
    }
    func change(_ edit: (inout [SceneObject]) -> Void) {
        endVisibilityPaint()
        record(historyState)
        redoStates.removeAll(); edit(&objects); ObjectList.tidy(&objects, &folders, &listOrder); isDirty = true; refreshUndo()
    }
    /// A change to the list (parts, folders and their order) as one undo step; nothing is recorded if nothing changed.
    private func changeList(_ edit: (inout [SceneObject], inout [ObjectFolder], inout [UUID]) -> Void) {
        var nextObjects = objects, nextFolders = folders, nextOrder = listOrder
        edit(&nextObjects, &nextFolders, &nextOrder)
        ObjectList.tidy(&nextObjects, &nextFolders, &nextOrder)
        guard nextFolders != folders || nextOrder != listOrder || nextObjects.map(\.id) != objects.map(\.id)
                || zip(nextObjects, objects).contains(where: { $0.folder != $1.folder || $0.isVisible != $1.isVisible }) else { return }
        endVisibilityPaint()
        record(historyState)
        redoStates.removeAll(); objects = nextObjects; folders = nextFolders; listOrder = nextOrder; isDirty = true; refreshUndo()
    }

    // MARK: Folders

    /// Folders don't hold folders, so with a folder picked there's no new folder to make. With nothing selected, a new
    /// folder is empty and goes at the top of the list.
    var canMakeFolder: Bool { selectedFolders.isEmpty }
    /// Puts the selected parts in a new folder ("Folder 1"…) where the first of them is in the list.
    func newFolder() {
        guard busyMessage == nil, interactionStart == nil, canMakeFolder else { return }
        let folder = ObjectFolder(name: ObjectFolder.nextName(folders)), ids = selection
        let first = objects.first { ids.contains($0.id) }
        let place = first.map { $0.folder ?? $0.id }
        changeList { objects, folders, order in
            ObjectList.placeFolder(folder, before: place ?? order.first, &objects, &folders, &order)
            ObjectList.move(objects.filter { ids.contains($0.id) }.map(\.id), to: .inFolder(folder.id, before: nil),
                            &objects, &folders, &order)
        }
    }
    /// Picks folders in the list: their parts are selected with them.
    func selectFolders(_ ids: Set<UUID>, adding: Bool = false) {
        selectingFolders = true; defer { selectingFolders = false }
        let parts = Set(objects.filter { $0.folder.map(ids.contains) == true }.map(\.id))
        if adding { selection.formUnion(parts); selectedFolders.formUnion(ids) } else { selection = parts; selectedFolders = ids }
    }
    func deselectFolder(_ id: UUID) {
        selectingFolders = true; defer { selectingFolders = false }
        selection.subtract(objects.filter { $0.folder == id }.map(\.id)); selectedFolders.remove(id)
    }
    /// Deletes folders with everything in them.
    func deleteFolders(_ ids: Set<UUID>) {
        guard busyMessage == nil, interactionStart == nil, !ids.isEmpty else { return }
        changeList { objects, folders, _ in
            objects.removeAll { $0.folder.map(ids.contains) == true }
            folders.removeAll { ids.contains($0.id) }
        }
        pruneSelection()
    }
    func renameFolder(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, busyMessage == nil, let i = folders.firstIndex(where: { $0.id == id }), folders[i].name != name else { return }
        changeList { _, folders, _ in folders[i].name = name }
    }
    /// Collapsing only changes the view, so it's saved but isn't an undo step.
    func toggleFolderCollapsed(_ id: UUID) {
        guard let i = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[i].isCollapsed.toggle(); isDirty = true
    }
    /// The folder's eye. Its parts keep their own eyes: showing the folder again shows just the ones that were showing.
    func toggleFolderVisible(_ id: UUID) {
        guard busyMessage == nil, interactionStart == nil, let i = folders.firstIndex(where: { $0.id == id }) else { return }
        let show = !folders[i].isVisible
        changeList { _, folders, _ in folders[i].isVisible = show }
        if !show { selection.subtract(objects.filter { $0.folder == id }.map(\.id)) }
    }
    /// Takes the folder away; its parts stay where they are in the list.
    func removeFolder(_ id: UUID) {
        guard busyMessage == nil, interactionStart == nil else { return }
        changeList { objects, folders, order in
            let parts = objects.filter { $0.folder == id }.map(\.id)
            let index = order.firstIndex(of: id) ?? order.count
            folders.removeAll { $0.id == id }
            for i in objects.indices where objects[i].folder == id { objects[i].folder = nil }
            order.removeAll { $0 == id }; order.insert(contentsOf: parts, at: min(index, order.count))
        }
    }
    private func refreshUndo() { canUndo = !undoStates.isEmpty; canRedo = !redoStates.isEmpty }
    func undo() {
        endVisibilityPaint()
        guard busyMessage == nil, let previous = undoStates.popLast() else { return }
        redoStates.append(historyState); objects = previous.objects; material = previous.material; folders = previous.folders; listOrder = previous.order
        isDirty = true; refreshUndo()
        pruneSelection()
    }
    func redo() {
        endVisibilityPaint()
        guard busyMessage == nil, let next = redoStates.popLast() else { return }
        undoStates.append(historyState); objects = next.objects; material = next.material; folders = next.folders; listOrder = next.order
        isDirty = true; refreshUndo()
        pruneSelection()
    }
    func selectMaterial(_ id: String) {
        guard busyMessage == nil else { return }
        let next = materials.first { $0.id == id } ?? (material?.id == id ? material : nil)
        guard next != material else { return }
        change { _ in }; material = next
        UserDefaults.standard.set(next?.id, forKey: lastResinKey + "." + printerKey)
    }
    /// The selected printer's model (nil: none). The resin list and export follow it.
    @Published private(set) var printerModel: PrinterModel?
    /// Each printer's built-in resins, read once (a Workshop library takes a moment), by printer name.
    private var builtInMaterials: [String: [MaterialProfile]] = [:]
    private var loadingMaterials: Set<String> = []
    /// Resin names are kept under the printer's name (`MaterialProfile.printer`); with no printer, the first known one's.
    var printerKey: String { (printerModel ?? .fallback).rawValue }
    /// The selected printer's profile, for export.
    var printerProfile: PrinterProfile { get throws { try PrinterProfile.of((printerModel ?? .fallback).definition) } }

    /// Resins made in Resinroom, for any printer. Kept on this Mac only.
    @Published private(set) var customResins: [MaterialProfile] = {
        guard let data = UserDefaults.standard.data(forKey: "customResins") else { return [] }
        return (try? JSONDecoder().decode([MaterialProfile].self, from: data)) ?? []
    }()

    /// Shows only the selected printer's resins: its built-in ones, then yours. A resin from another printer is let
    /// go; the one last chosen for this printer comes back.
    func usePrinter(_ model: PrinterModel?) {
        printerModel = model
        materialLibraryError = nil
        if builtInMaterials[printerKey] == nil { loadMaterials() } else { refreshMaterials() }
    }
    private func refreshMaterials() {
        let builtIn = builtInMaterials[printerKey] ?? []
        materials = builtIn + customResins.filter { $0.printer == printerKey }
        if let material, material.printer != printerKey { self.material = nil }
        guard material == nil else { return }
        let id = UserDefaults.standard.string(forKey: lastResinKey + "." + printerKey) ?? UserDefaults.standard.string(forKey: lastResinKey)
        material = materials.first { $0.id == id }
    }

    /// Adds or replaces a custom resin. A new one, or the one in use, becomes this plate's resin.
    func saveCustomResin(_ resin: MaterialProfile) {
        let isNew = !customResins.contains { $0.id == resin.id }
        if let i = customResins.firstIndex(where: { $0.id == resin.id }) { customResins[i] = resin } else { customResins.append(resin) }
        storeCustomResins(); refreshMaterials()
        guard resin.printer == printerKey, isNew || material?.id == resin.id else { return }
        change { _ in }; material = resin
        UserDefaults.standard.set(resin.id, forKey: lastResinKey + "." + printerKey)
    }
    func deleteCustomResin(_ id: String) {
        customResins.removeAll { $0.id == id }; storeCustomResins()
        if material?.id == id { change { _ in }; material = nil }
        refreshMaterials()
    }
    private func storeCustomResins() { UserDefaults.standard.set(try? JSONEncoder().encode(customResins), forKey: "customResins") }

    private func loadMaterials() {
        let definition = (printerModel ?? .fallback).definition
        guard loadingMaterials.insert(definition.name).inserted else { return }
        isLoadingMaterials = true
        Task {
            defer { loadingMaterials.remove(definition.name); isLoadingMaterials = !loadingMaterials.isEmpty }
            do {
                builtInMaterials[definition.name] = try await Task.detached(priority: .userInitiated) {
                    try PrinterProfile.of(definition).materials()
                }.value
                refreshMaterials()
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
                // Also readies the part's lowest-point index, so its first turn or resize doesn't stall building it.
                let worker = Task.detached(priority: .utility) { BuildPlate.prepareLowestPoint(mesh); return try MeshInspection.inspect(mesh) }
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
    func apply(_ transform: Transform) {
        guard let id = selected?.id else { return }
        apply([id: transform])
    }
    func apply(_ transforms: [UUID: Transform]) {
        guard !transforms.isEmpty else { return }
        guard transforms.values.allSatisfy(\.isValid) else { errorMessage = "Enter finite coordinates and a positive scale between 0.0001 and 10000."; return }
        var next = objects
        var changed = false
        for i in next.indices {
            if let t = transforms[next[i].id], next[i].transform != t { next[i].transform = t; changed = true }
        }
        guard changed else { return }
        let ids = Set(transforms.keys)
        BuildPlate.raiseToPlate(&next, ids: Set(selectedObjects.map(\.id)).union(ids))
        BuildPlate.settleOnPlate(&next, before: objects, ids: ids)
        guard zip(objects, next).contains(where: { $0.transform != $1.transform }) else { return }
        change { $0 = next }
    }
    /// Live gizmo drags update the scene directly and record a single undo step when they end.
    func beginInteraction() { interactionStart = historyState }
    /// Applies live transforms by object ID; the whole batch is skipped if any value is invalid.
    func preview(_ transforms: [UUID: Transform], restOnPlate: Bool = false) {
        guard let start = interactionStart, transforms.values.allSatisfy(\.isValid) else { return }
        var next = objects
        for i in next.indices { if let t = transforms[next[i].id] { next[i].transform = t } }
        if restOnPlate {
            // The same settling release does (endInteraction), applied as it goes.
            let ids = Set(transforms.keys)
            BuildPlate.raiseToPlate(&next, ids: Set(selectedObjects.map(\.id)).union(ids))
            BuildPlate.settleOnPlate(&next, before: start.objects, ids: ids)
        }
        objects = next
    }
    func endInteraction() {
        guard let start = interactionStart else { return }; interactionStart = nil
        let changedIDs = Set(zip(start.objects, objects).filter { $0.transform != $1.transform }.map { $1.id })
        if !changedIDs.isEmpty {
            var settled = objects
            BuildPlate.raiseToPlate(&settled, ids: Set(selectedObjects.map(\.id)).union(changedIDs))
            BuildPlate.settleOnPlate(&settled, before: start.objects, ids: changedIDs)
            if zip(settled, objects).contains(where: { $0.transform != $1.transform }) { objects = settled }
            if zip(start.objects, objects).contains(where: { $0.transform != $1.transform }) {
                record(start)
                redoStates.removeAll(); isDirty = true; refreshUndo()
            }
        }
        // If live drag preview ran without full validation/cups, settle immediately with the full plan.
        if supportNeedsSettle {
            supportNeedsSettle = false
            scheduleSupportPlan(immediate: true)
        }
    }
    /// Centres the selection as a group, keeping the parts' relative positions, with its lowest point on the plate.
    /// What a tool's reset puts back: Move centres and drops, Rotate turns back to 0°, Scale returns to 100%.
    static func resetComponent(_ tool: TransformTool) -> TransformReset.Component {
        tool == .rotate ? .rotate : (tool == .scale ? .scale : .move)
    }
    /// Whether a reset would change anything (for menus).
    func canReset(_ component: TransformReset.Component) -> Bool {
        busyMessage == nil && !selectedObjects.isEmpty && TransformReset.canApply(to: objects, selection: selection, component: component)
    }
    func resetTransform(_ component: TransformReset.Component) {
        guard busyMessage == nil,interactionStart == nil,!selectedObjects.isEmpty else { return }
        NSApp.keyWindow?.makeFirstResponder(nil)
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
    /// Packs the selected parts (two or more) across the plate, as if they were the only ones on it. Parts that
    /// aren't selected, shown or hidden, are left where they are; the plate check flags any overlap before printing.
    func arrange() {
        guard busyMessage == nil, selectedObjects.count >= 2 else { return }
        let snapshot = selectedObjects
        let revision = plateRevision
        let request = UUID()
        generation = request
        let radius = snapshot.compactMap { SupportScene.settings(for: $0, defaults: nil)?.padRadius }.max().map(Float.init) ?? 0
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
                let changed = zip(snapshot, arranged).contains {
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
                let entries = try SupportPreviewCache.seed(objects:prepared,plan:result.supports,thickness:thickness,buildFullMesh:false)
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
                supportEstimateRevision = plateRevision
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
        guard busyMessage == nil, !selection.isEmpty, interactionStart == nil else { return }
        guard let copies = copies(of: selection) else { return }
        change { $0.append(contentsOf: copies) }; selection = Set(copies.map(\.id))
    }
    /// Copies placed clear of the other parts and their supports, or nil (with the reason shown) when they can't be.
    private func copies(of ids: Set<UUID>) -> [SceneObject]? {
        guard visibleObjects.allSatisfy({ SupportScene.settings(for: $0, defaults: nil)?.isValid != false }) else {
            errorMessage = "Fix the support settings before duplicating with support clearance."; return nil
        }
        let padding = visibleObjects.compactMap { SupportScene.settings(for: $0, defaults: nil)?.padRadius }.max().map(Float.init) ?? 0
        do {
            let copies = try SceneDuplicator.copies(of: ids,in: objects,padding: padding,lift: supportPreviewLift)
            return copies.isEmpty ? nil : copies
        } catch { errorMessage = error.localizedDescription; return nil }
    }
    /// Objects list drag: puts the parts at `place`, in their list order, or with `copying` (Option held) puts copies
    /// there instead, placed like Duplicate. Dragging a whole folder (`wholeFolder`) moves it; copying one makes a new
    /// folder. One undo step.
    func moveInList(_ ids: [UUID], to place: ObjectList.Place, copying: Bool, wholeFolder: UUID? = nil) {
        guard busyMessage == nil, interactionStart == nil, !ids.isEmpty || wholeFolder != nil else { return }
        let before: UUID? = { if case .top(let item) = place { return item }; return nil }()
        if let wholeFolder, let folder = folders.first(where: { $0.id == wholeFolder }) {
            if copying {
                let copies = ids.isEmpty ? [] : self.copies(of: Set(ids))
                guard let copies else { return }
                var copy = ObjectFolder(name: folder.name + " copy"); copy.isCollapsed = folder.isCollapsed
                changeList { objects, folders, order in
                    ObjectList.placeFolder(copy, contents: copies, before: before, &objects, &folders, &order)
                }
                selectFolders([copy.id])
            } else {
                changeList { objects, folders, order in ObjectList.placeFolder(folder, before: before, &objects, &folders, &order) }
            }
            return
        }
        if copying {
            guard let copies = copies(of: Set(ids)) else { return }
            changeList { objects, folders, order in ObjectList.insert(copies, at: place, &objects, &folders, &order) }
            selection = Set(copies.map(\.id))
        } else {
            changeList { objects, folders, order in ObjectList.move(ids, to: place, &objects, &folders, &order) }
        }
    }
    func deleteFromKeyboard() {
        guard !(NSApp.keyWindow?.firstResponder is NSTextView) else { return }
        deleteSelection()
    }
    /// Deletes the selected parts, and any picked folders along with them. A folder whose parts are deleted stays.
    func deleteSelection() {
        guard busyMessage == nil, !selection.isEmpty || !selectedFolders.isEmpty, interactionStart == nil else { return }
        let ids = selection, pickedFolders = selectedFolders
        changeList { objects, folders, _ in
            objects.removeAll { ids.contains($0.id) || $0.folder.map(pickedFolders.contains) == true }
            folders.removeAll { pickedFolders.contains($0.id) }
        }
        selection = objects.last.map { [$0.id] } ?? []
    }
    func frameSelection() {
        if let bounds = selectionBounds { cameraCommand = .init(action: .frame(bounds)) }
        else { cameraCommand = .init(action: .home) }
    }
    func chooseImport() {
        guard busyMessage == nil else { return }
        let panel = OpenPanels.models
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
        importedIDs = []; importQueue = files; batchUnit = nil
        advanceImportQueue()
    }
    /// The units chosen for the first STL or OBJ of an import; the rest of the same import use them without asking.
    private var batchUnit: ImportUnit?
    /// STL and OBJ files still waiting in this import after the one being asked about, which take the same units.
    var pendingImportOthers: Int { importQueue.filter { ["stl","obj"].contains($0.pathExtension.lowercased()) }.count }
    /// The units dialog's Import: these units for this file and the rest of the import.
    func confirmPendingImport(unit: ImportUnit) {
        guard let url = pendingImport else { return }
        batchUnit = unit; importModel(url: url, unit: unit)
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
        if ["stl","obj"].contains(next.pathExtension.lowercased()) {
            if let batchUnit { importModel(url: next, unit: batchUnit) } else { importUnitDialogActive = true; pendingImport = next }
        } else { importModel(url: next,unit: .millimeters) }
    }
    func importModel(url: URL, unit: ImportUnit) {
        pendingImport = nil; busyMessage = "Importing \(url.lastPathComponent)…"
        importProgress = ["stl","obj","fbx"].contains(url.pathExtension.lowercased()) ? 0 : nil
        let revision = UUID(); generation = revision
        job = Task {
            let worker = Task.detached(priority: .userInitiated) {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                return try MeshImporter.load(url: url, unit: unit) { [weak self] fraction in
                    Task { @MainActor in
                        guard let self, self.generation == revision, let shown = self.importProgress, fraction > shown else { return }
                        self.importProgress = fraction
                    }
                }
            }
            do {
                let mesh = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                guard !Task.isCancelled, generation == revision else { return }
                var object = SceneObject(name: url.deletingPathExtension().lastPathComponent, mesh: mesh)
                object.centerOnPlate(); change { $0.append(object) }
                importedIDs.insert(object.id); selection = importedIDs; importCount &+= 1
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

    /// Asks Prepare to check the plate before exporting; it shows the check sheet only when there's something to see.
    @Published private(set) var exportRequest = 0
    /// The Send button's route to the same check, so the dialog can say "send".
    func requestSend() { requestExport(); exportIsSend = true }
    /// Whether the check dialog was opened by the Send button rather than Export in the File menu.
    @Published private(set) var exportIsSend = false
    func requestExport() {
        exportIsSend = false
        guard busyMessage == nil, !visibleObjects.isEmpty else { return }
        exportRequest &+= 1
    }

    /// Hands a finished print file to the printer; it calls back with nil once printing, or why not.
    /// `preview` is a rendered picture of the plate (PNG), shown while it prints.
    typealias SendPrint = (_ file: Data, _ name: String, _ preview: Data?, _ done: @escaping (String?) -> Void) -> Void

    /// `printer` is the selected printer's name, shown at the top of the export dialog with the resin. With `send`, the
    /// file goes to the printer and starts instead of being saved (the check dialog already confirmed it).
    func exportPrint(printer: String? = nil, send: SendPrint? = nil) {
        guard busyMessage == nil, !visibleObjects.isEmpty else { return }
        let profile: PrinterProfile
        do { profile = try printerProfile } catch { errorMessage = error.localizedDescription; return }
        let chosen = material
        let settings: PP1Writer.LayerSettings?
        do { settings = try chosen.map(PP1Writer.LayerSettings.init(preset:)) } catch { errorMessage = error.localizedDescription; return }
        if send == nil {
            let summary: String
            if let chosen, let s = settings {
                summary = "Material: \(chosen.label) (\(chosen.film)) — \(s.thickness.formatted()) mm layers, bottom \(s.bottomExposure.formatted()) s × \(s.bottomLayers), normal \(s.exposure.formatted()) s, lift \(s.liftHeight.formatted()) mm."
            } else {
                let bottom = profile.layers.first, normal = profile.layers.last
                let resin = materials.first { $0.id == profile.activeResin }?.label ?? "the printer’s default settings"
                summary = "No material selected, so it uses \(resin): \(normal.map { "\($0.thickness.formatted()) mm" } ?? "") layers, bottom \(bottom?.exposure.formatted() ?? "?") s, normal \(normal?.exposure.formatted() ?? "?") s."
            }
            let alert = NSAlert(); alert.messageText = "Export a print file"
            let unsupported = visibleObjects.filter { SupportScene.settings(for: $0, defaults: nil) == nil }.count
            let supportNote = unsupported == 0 ? "All use their own support settings."
                : "\(unsupported) without supports must rest flat on the plate; the rest use their own support settings."
            alert.informativeText = """
            Printer: \(printer ?? "None selected")
            Resin: \(chosen?.label ?? "None selected")

            \(visibleObjects.count == 1 ? "1 part" : "\(visibleObjects.count) parts"). \(supportNote)

            \(summary)

            Plate orientation is unverified until the calibration print has been checked.
            """
            alert.addButton(withTitle: "Export…"); alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        let name = projectURL?.deletingPathExtension().lastPathComponent ?? "Untitled plate"
        var destination: URL?
        if send == nil {
            let panel = NSSavePanel(); panel.allowedContentTypes = [UTType(filenameExtension: profile.fileExtension) ?? .data]
            panel.nameFieldStringValue = name + "." + profile.fileExtension
            guard panel.runModal() == .OK, let url = panel.url else { return }
            destination = url
        }
        let snapshot = visibleObjects, cancel = CancelFlag(), revision = UUID(), file = profile
        // The supports on screen, where they stand now, so the print has exactly those. Planned at the material's layer
        // height, so only reused when there is a material (otherwise the printer's own height applies).
        let planned = chosen != nil ? currentSupportPlan : nil
        // Pictures of just the parts, framed like Focus: one for the printer's screen (in the file), and when sending,
        // one for the printer popover's Plate view (16:9).
        let picture = (objects: SupportScene.displayObjects(snapshot, defaults: nil), supports: supportMeshes, lift: supportPreviewLift)
        let sending = send != nil
        let supported = snapshot.contains { SupportScene.settings(for: $0, defaults: nil) != nil }
        guard snapshot.allSatisfy({ SupportScene.settings(for: $0, defaults: nil)?.isValid != false }) else { errorMessage = "Some support values are out of range. Fix them in the Supports section first."; return }
        exportCancel = cancel; generation = revision; exportPercent = -1; busyMessage = "Slicing… 0%"
        job = Task {
            do {
                let (data, preview) = try await Task.detached(priority: .userInitiated) {
                    let report: @Sendable (Double) -> Void = { fraction in
                        Task { @MainActor [weak self] in self?.showExportProgress(fraction, revision: revision) }
                    }
                    // A failed picture never stops the print: the file falls back to its top view.
                    let screen = try? ProjectThumbnailRenderer.render(objects: picture.objects, supports: picture.supports, lift: picture.lift,
                                                                      width: 800, height: 600, maximumBytes: nil, focused: true, plate: false)
                    let data = supported
                        ? try PlateExport.exportWithSupports(snapshot, printer: file, material: chosen, settings: nil, planned: planned, picture: screen,
                                                             progress: report, isCancelled: cancel.isSet)
                        : try PlateExport.export(snapshot, printer: file, material: chosen, antialias: true, picture: screen,
                                                 progress: report, isCancelled: cancel.isSet)
                    if let destination { try data.write(to: destination, options: .atomic) }
                    Task { @MainActor [weak self] in if self?.generation == revision { self?.busyMessage = "Verifying print file…" } }
                    // Re-read what was written: every entry's CRC and every layer's pixel count must check out.
                    let written = try destination.map { try Data(contentsOf: $0) } ?? data
                    switch file.format {
                    case .goo(let printer, _): try GooWriter.verify(written, printer: printer)
                    case .cxdlp(let printer, _): try CXDLPWriter.verify(written, printer: printer)
                    case .ctb(let printer, _): try CTBWriter.verify(written, printer: printer)
                    case .pp1:
                        let pp1 = try PP1File(archive: ZipArchive(data: written))
                        for i in pp1.layers.indices { guard !cancel.isSet() else { throw CancellationError() }; _ = try pp1.layer(i) }
                    }
                    // A failed picture never stops the print.
                    let preview = sending ? try? ProjectThumbnailRenderer.render(objects: picture.objects, supports: picture.supports, lift: picture.lift,
                                                                                  width: 640, height: 360, maximumBytes: nil, focused: true, plate: false) : nil
                    return (data, preview)
                }.value
                guard generation == revision else { return }
                busyMessage = nil; exportCancel = nil
                if let destination { operationNotice = Notice(text: "Exported \(destination.lastPathComponent)"); return }
                // The header shows the upload, then the print; only a problem needs saying here.
                send?(data, name, preview) { [weak self] failure in
                    if let failure { self?.errorMessage = failure } else { self?.operationNotice = Notice(text: "Printing \(name)") }
                }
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
        guard busyMessage == nil, saveTask == nil else { return }
        NSApp.keyWindow?.makeFirstResponder(nil)
        guard objects.allSatisfy({ $0.supports?.settings.isValid != false }) else { errorMessage = "Fix the support settings before saving the project."; return }
        var destination = asNew || projectURL?.pathExtension.lowercased() != "resin" ? nil : projectURL
        if destination == nil {
            let panel = NSSavePanel(); panel.allowedContentTypes = [UTType(exportedAs: "com.robbietilton.resinroom.project")]
            panel.nameFieldStringValue = (projectURL?.deletingPathExtension().lastPathComponent ?? "Untitled")+".resin"
            guard panel.runModal() == .OK else { return }; destination = panel.url
        }
        guard let destination else { return }
        let snapshot = Project(objects: objects, material: material, folders: folders, order: listOrder)
        let savedVersion = dirtyRevision
        let thumbnailSupports = supportMeshes, thumbnailLift = supportPreviewLift, thumbnailObjects = SupportScene.displayObjects(snapshot.objects, defaults: nil)
        savingMessage = "Saving project…"
        saveTask = Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    var project = snapshot
                    // Thumbnail failure must never prevent saving the actual project.
                    project.thumbnailPNG = try? ProjectThumbnailRenderer.render(objects: thumbnailObjects,supports: thumbnailSupports,lift: thumbnailLift)
                    try project.data().write(to: destination, options: .atomic)
                }.value
                projectURL = destination
                if dirtyRevision == savedVersion { isDirty = false }
                savingMessage = nil; saveTask = nil
                noteRecent(destination)
            } catch { savingMessage = nil; saveTask = nil; errorMessage = error.localizedDescription }
        }
    }
    // MARK: Supports preview

    private func scheduleSupportPlan(immediate: Bool = false) {
        guard !installingAutoPrepare,!installingProject else { return }
        let isDragging = interactionStart != nil
        supportWork?.cancel(); supportTask?.cancel()
        let revision = UUID(); supportGeneration = revision
        supportCache.retain(objects:objects)
        // A part still hollowing has no final shape to plan for. This runs again as soon as it does.
        if visibleObjects.contains(where: \.hollowIsPending) {
            supportNeedsSettle = false; supportMessage = "Planning supports…"; return
        }
        guard showSupports,!visibleObjects.isEmpty else {
            supportNeedsSettle = false
            supportEntries = []; supportMeshes = []; supportPlacements = []; supportMessage = nil; return
        }
        guard visibleObjects.allSatisfy({ SupportScene.settings(for: $0, defaults: nil)?.isValid != false }) else {
            supportNeedsSettle = false
            supportEntries = []; supportMeshes = []; supportPlacements = []; supportMessage = "Some support values are out of range."; return
        }
        let thickness = material.flatMap { try? PP1Writer.LayerSettings(preset:$0).thickness } ?? 0.05
        let requests = SupportPreviewCache.requests(objects:visibleObjects,settings:lastUsedSupportSettings,thickness:thickness)
        // Publish cached, carried, or exact-transform stand-in groups synchronously; any group whose tilt/scale
        // invalidated its supports hides immediately so the rotating part never clips through stale supports.
        presentSupports(shownEntries(requests))
        let missing = requests.filter { supportCache.entry(for:$0) == nil }
        guard !missing.isEmpty else {
            supportNeedsSettle = false
            supportEstimateRevision = plateRevision
            return
        }
        supportEstimateRevision = nil
        if isDragging {
            // Fast live preview after a brief pause/step during tilt or scale: skips suction-cup scanning, validation
            // re-slicing and CPU cylinder meshing, and only presents if the part is still at that exact pose.
            supportNeedsSettle = true
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated { self?.planDragSupports(revision, requests: requests, missing: missing) }
            }
            supportWork = work
            // A dense live plan can outlast many drag events. Wait for a real pause.
            let faces = visibleObjects.reduce(0) { $0 + $1.mesh.triangleCount }
            DispatchQueue.main.asyncAfter(deadline: .now() + (faces >= 250_000 ? 0.18 : 0.03), execute: work)
            return
        }
        supportNeedsSettle = false
        // Hand edits and drag-release settles start at once. Other changes wait briefly in case more follow.
        let handEditOnly = missing.allSatisfy { request in supportEntries.contains { SupportPreviewCache.carried($0,to:request) != nil } }
        let delay: Double = (immediate || handEditOnly) ? 0 : 0.04
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.planSupports(revision,requests:requests,missing:missing) }
        }
        supportWork = work
        if delay == 0 {
            work.perform()
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }
    /// Fast live drag preview: skips suction-cup scanning, validation re-slicing and CPU cylinder meshing so new
    /// supports pop in quickly whenever the user pauses or steps during a tilt/scale, with zero stale-support clipping.
    private func planDragSupports(_ revision: UUID, requests: [SupportPreviewCache.Request], missing: [SupportPreviewCache.Request]) {
        supportTask = Task {
            do {
                var built: [UUID: SupportPreviewCache.Entry] = [:]
                for request in missing {
                    try Task.checkCancellation()
                    let entry = try await supportWorker.build(request, dragging: true)
                    guard supportGeneration == revision, !Task.isCancelled else { return }
                    if let id = request.objects.first?.id { built[id] = entry }
                }
                guard supportGeneration == revision, !Task.isCancelled else { return }
                let entries = requests.compactMap { request -> SupportPreviewCache.Entry? in
                    supportCache.entry(for: request) ?? request.objects.first.flatMap { built[$0.id] }
                }
                presentSupports(entries)
            } catch {
                // Mid-drag failures (e.g. momentarily clipping the plate) stay quiet until release.
            }
        }
    }
    private func planSupports(_ revision: UUID,requests:[SupportPreviewCache.Request],missing:[SupportPreviewCache.Request]) {
        supportMessage = "Planning supports…"
        supportTask = Task {
            do {
                for request in missing {
                    try Task.checkCancellation()
                    let entry = try await supportWorker.build(request, dragging: false)
                    guard supportGeneration == revision,!Task.isCancelled else { return }
                    supportCache.insert(entry)
                    presentSupports(shownEntries(requests), planning: true)
                }
                supportMessage = nil
                supportEstimateRevision = plateRevision
            } catch {
                guard supportGeneration == revision,!Task.isCancelled else { return }
                // Keep unaffected cached groups on a failure rather than clearing the entire plate.
                supportMessage = error.localizedDescription
            }
        }
    }
    /// Finished plans, or for a group waiting on a hand edit, hollow/holes change, or drag settle at the exact same
    /// transform, what is already showing.
    private func shownEntries(_ requests:[SupportPreviewCache.Request]) -> [SupportPreviewCache.Entry] {
        let current = supportEntries
        return requests.compactMap { request in
            supportCache.entry(for:request)
                ?? current.lazy.compactMap { SupportPreviewCache.carried($0,to:request) }.first
                ?? current.lazy.compactMap { SupportPreviewCache.standIn($0,for:request) }.first
        }
    }
    private func presentSupports(_ entries:[SupportPreviewCache.Entry], planning: Bool = false) {
        supportEntries = entries
        let commonLift = Double(supportPreviewLift)
        supportMeshes = entries.compactMap { entry in
            let placement = entry.placement.raised(Float(entry.plan.lift - commonLift))
            if !entry.rods.isEmpty || entry.raft != nil {
                return SupportPreviewCache.MeshInstance(raft: entry.raft, rods: entry.rods, rodsID: entry.rodsID, placement: placement, objectIDs: entry.plan.objectIDs)
            }
            return entry.mesh.map { SupportPreviewCache.MeshInstance(mesh: $0, placement: placement, objectIDs: entry.plan.objectIDs) }
        }
        supportPlacements = entries.map { entry in
            .init(plan: entry.plan, stored: entry.placement, display: entry.placement.raised(Float(entry.plan.lift - commonLift)))
        }
        if !planning, supportMessage != nil { supportMessage = nil }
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
        let snapshot = Project(objects: objects, material: material, folders: folders, order: listOrder), url = Self.recoveryURL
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
                objects = project.objects; material = project.material; folders = project.folders; listOrder = project.order
                selection = objects.first.map { [$0.id] } ?? []; projectURL = nil
                undoStates.removeAll(); redoStates.removeAll(); refreshUndo(); busyMessage = nil; isDirty = true
                cameraCommand = .init(action: .home)
            } catch { busyMessage = nil; errorMessage = "The recovered plate couldn’t be read: \(error.localizedDescription)" }
        }
    }

    private var documentName: String { projectURL?.deletingPathExtension().lastPathComponent ?? "Untitled" }
    /// Waits for any in-flight background save to finish.
    func waitForSave() async { await saveTask?.value }
    /// Saves and waits for it to finish. False when the save was cancelled or failed, so nothing gets lost.
    func saveAndWait() async -> Bool {
        if let active = saveTask { await active.value }
        if isDirty {
            save()
            await saveTask?.value
        }
        return !isDirty
    }
    /// Before quitting: Save, Don't Save or Cancel. No question when there's nothing unsaved.
    func askToSaveBeforeQuitting() -> SaveChangesDialog.Choice {
        guard isDirty else { return .discard }
        return SaveChangesDialog.run(name: documentName)
    }
    /// An empty, untitled plate (asking to save first when there are unsaved changes). The material stays as chosen.
    func newProject() {
        guard busyMessage == nil,pendingImport == nil,!importUnitDialogActive,importQueue.isEmpty,interactionStart == nil else { return }
        NSApp.keyWindow?.makeFirstResponder(nil)
        let revision = UUID(); generation = revision
        job = Task {
            guard await confirmDiscardForOpening(),!Task.isCancelled,generation == revision else { return }
            installProject(Project(objects: [], material: material), url: nil); busyMessage = nil
        }
    }
    private static func currentRecents() -> [URL] {
        NSDocumentController.shared.recentDocumentURLs.filter { FileManager.default.fileExists(atPath: $0.path) }
    }
    private func noteRecent(_ url: URL) {
        NSDocumentController.shared.noteNewRecentDocumentURL(url); recentProjects = Self.currentRecents()
    }
    func clearRecentProjects() {
        NSDocumentController.shared.clearRecentDocuments(nil); recentProjects = []
    }
    func openProject() {
        guard busyMessage == nil,pendingImport == nil,!importUnitDialogActive,importQueue.isEmpty else { return }
        let panel = OpenPanels.project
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
        switch await SaveChangesDialog.begin(name: documentName, on: window) {
        case .save: busyMessage = nil; let saved = await saveAndWait(); if saved { busyMessage = "Opening project…" }; return saved
        case .discard: return true
        case .cancel: return false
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
                noteRecent(url)
            } catch {
                guard generation == revision else { return }
                busyMessage = nil; openingProjectURL = nil
                if !(error is CancellationError) { errorMessage = error.localizedDescription }
            }
        }
    }
    private func installProject(_ project: Project,url: URL?) {
        // Publish a coherent document, then launch each derived job once with its saved settings.
        supportWork?.cancel(); supportTask?.cancel(); supportGeneration = UUID()
        supportNeedsSettle = false
        inspectionTask?.cancel()
        installingProject = true
        supportCache = SupportPreviewCache(); supportEntries = []; supportMeshes = []; supportPlacements = []; supportMessage = nil
        inspections = [:]; inspectionMessages = [:]; inspectedIDs = []
        objects = project.objects; material = project.material; folders = project.folders; listOrder = project.order
        showExternalPrint = false; transformPanel = nil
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


