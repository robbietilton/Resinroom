import AppKit
import Combine
import ResinroomCore
import UniformTypeIdentifiers

@MainActor
final class Workspace: ObservableObject {
    @Published var objects: [SceneObject] = []
    @Published var selection: UUID?
    @Published var pendingImport: URL?
    @Published var errorMessage: String?
    @Published var busyMessage: String?
    @Published var isDirty = false { didSet { scheduleRecovery() } }
    @Published var projectURL: URL?
    @Published var cameraCommand: CameraCommand = .init(action: .home)
    @Published var canUndo = false
    @Published var canRedo = false
    @Published var materials: [MaterialProfile] = []
    @Published var isLoadingMaterials = false
    @Published var materialLibraryError: String?
    private var attemptedMaterialLoad = false
    @Published var material: MaterialProfile?
    @Published var inspections: [UUID: MeshInspection] = [:]
    @Published var tool: TransformTool = .move
    private var interactionStart: Project?
    private var undoStates: [Project] = []
    private var redoStates: [Project] = []
    private var job: Task<Void, Never>?
    private var recoveryWork: DispatchWorkItem?
    private var recoveryWriting = false, recoveryPending = false
    private var generation = UUID()
    var selected: SceneObject? { objects.first { $0.id == selection } }
    var title: String { (projectURL?.deletingPathExtension().lastPathComponent ?? "Untitled plate") + (isDirty ? " •" : "") }

    func change(_ edit: (inout [SceneObject]) -> Void) {
        undoStates.append(Project(objects: objects, material: material))
        if undoStates.count > 40 { undoStates.removeFirst() }
        redoStates.removeAll(); edit(&objects); isDirty = true; refreshUndo()
    }
    private func refreshUndo() { canUndo = !undoStates.isEmpty; canRedo = !redoStates.isEmpty }
    func undo() {
        guard let previous = undoStates.popLast() else { return }
        redoStates.append(Project(objects: objects, material: material)); objects = previous.objects; material = previous.material; isDirty = true; refreshUndo()
        if !objects.contains(where: { $0.id == selection }) { selection = objects.last?.id }
    }
    func redo() {
        guard let next = redoStates.popLast() else { return }
        undoStates.append(Project(objects: objects, material: material)); objects = next.objects; material = next.material; isDirty = true; refreshUndo()
        if !objects.contains(where: { $0.id == selection }) { selection = objects.last?.id }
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
    func inspectSelected() {
        guard busyMessage == nil, let object = selected else { return }
        busyMessage = "Checking mesh edges…"
        job = Task {
            do {
                let report = try await Task.detached(priority: .userInitiated) { try MeshInspection.inspect(object.mesh) }.value
                inspections[object.mesh.id] = report; busyMessage = nil
            } catch { busyMessage = nil; errorMessage = error.localizedDescription }
        }
    }
    func sample() {
        var object = SceneObject(name: "Calibration block", mesh: .calibrationBlock())
        object.transform.position.x = Float(objects.count)*35
        change { $0.append(object) }; selection = object.id; frameSelection()
    }
    func apply(_ transform: Transform) {
        guard transform.isValid else { errorMessage = "Enter finite coordinates and a positive scale between 0.0001 and 10000."; return }
        guard let i = objects.firstIndex(where: { $0.id == selection }), objects[i].transform != transform else { return }
        change { $0[i].transform = transform }
    }
    /// Live gizmo drags update the scene directly and record a single undo step when they end.
    func beginInteraction() { interactionStart = Project(objects: objects, material: material) }
    func preview(_ transform: Transform) {
        guard interactionStart != nil, transform.isValid, let i = objects.firstIndex(where: { $0.id == selection }) else { return }
        objects[i].transform = transform
    }
    func endInteraction() {
        guard let start = interactionStart else { return }; interactionStart = nil
        guard zip(start.objects, objects).contains(where: { $0.transform != $1.transform }) else { return }
        undoStates.append(start); if undoStates.count > 40 { undoStates.removeFirst() }
        redoStates.removeAll(); isDirty = true; refreshUndo()
    }
    func center() {
        guard let i = objects.firstIndex(where: { $0.id == selection }) else { return }
        change { $0[i].centerOnPlate() }
    }
    func arrange() {
        guard busyMessage == nil, !objects.isEmpty else { return }
        let snapshot = objects
        busyMessage = "Arranging parts…"
        job = Task {
            do {
                let arranged = try await Task.detached(priority: .userInitiated) {
                    try PlateArranger.arrange(snapshot)
                }.value
                if zip(objects, arranged).contains(where: { $0.transform != $1.transform }) {
                    change { $0 = arranged }
                }
                busyMessage = nil; cameraCommand = .init(action: .home)
            } catch { busyMessage = nil; errorMessage = error.localizedDescription }
        }
    }
    func drop() {
        guard let i = objects.firstIndex(where: { $0.id == selection }) else { return }
        change { $0[i].dropToPlate() }
    }
    func duplicate() {
        guard var copy = selected else { return }
        copy.id = UUID(); copy.name += " copy"; copy.transform.position.x += 10
        change { $0.append(copy) }; selection = copy.id
    }
    func deleteSelection() {
        guard let id = selection else { return }
        change { $0.removeAll { $0.id == id } }; selection = objects.last?.id
    }
    func frameSelection() {
        if let selected { cameraCommand = .init(action: .frame(selected.worldBounds)) }
        else { cameraCommand = .init(action: .home) }
    }
    func chooseImport() {
        guard busyMessage == nil else { return }
        let panel = NSOpenPanel(); panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: "stl")!, UTType(filenameExtension: "obj")!]
        panel.message = "Import mesh geometry. You’ll choose the file’s units next."
        if panel.runModal() == .OK { pendingImport = panel.url }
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
                object.centerOnPlate(); change { $0.append(object) }; selection = object.id
                busyMessage = nil; frameSelection()
            } catch {
                guard generation == revision else { return }
                busyMessage = nil
                if !(error is CancellationError) { errorMessage = error.localizedDescription }
            }
        }
    }
    func cancelJob() { generation = UUID(); job?.cancel(); job = nil; busyMessage = nil }

    func save(asNew: Bool = false) {
        guard busyMessage == nil else { return }
        var destination = asNew ? nil : projectURL
        if destination == nil {
            let panel = NSSavePanel(); panel.allowedContentTypes = [UTType(exportedAs: "com.robbietilton.resinroom.project")]
            panel.nameFieldStringValue = "Untitled.resinroom"
            guard panel.runModal() == .OK else { return }; destination = panel.url
        }
        guard let destination else { return }
        let snapshot = Project(objects: objects, material: material); busyMessage = "Saving project…"
        job = Task {
            do {
                try await Task.detached(priority: .userInitiated) { try snapshot.data().write(to: destination, options: .atomic) }.value
                projectURL = destination; isDirty = false; busyMessage = nil
            } catch { busyMessage = nil; errorMessage = error.localizedDescription }
        }
    }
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }

    private func writeRecovery() {
        guard isDirty, !objects.isEmpty else { return }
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
        guard objects.isEmpty, let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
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
                objects = project.objects; material = project.material; selection = objects.first?.id; projectURL = nil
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
        guard busyMessage == nil, confirmDiscard() else { return }
        let panel = NSOpenPanel(); panel.allowedContentTypes = [UTType(exportedAs: "com.robbietilton.resinroom.project")]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        busyMessage = "Opening project…"
        job = Task {
            do {
                let project = try await Task.detached(priority: .userInitiated) {
                    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                    guard size <= 512*1024*1024 else { throw ModelError.invalid("This prototype opens projects up to 512 MB.") }
                    return try Project.read(Data(contentsOf: url))
                }.value
                objects = project.objects; material = project.material; inspections.removeAll()
                selection = objects.first?.id; projectURL = url; isDirty = false
                undoStates.removeAll(); redoStates.removeAll(); refreshUndo(); busyMessage = nil
                cameraCommand = .init(action: .home)
            } catch { busyMessage = nil; errorMessage = error.localizedDescription }
        }
    }
}

enum TransformTool: String, CaseIterable, Identifiable {
    case select = "Select", move = "Move", rotate = "Rotate", scale = "Scale"
    var id: String { rawValue }
    var symbol: String { switch self { case .select: "cursorarrow"; case .move: "arrow.up.and.down.and.arrow.left.and.right"; case .rotate: "arrow.triangle.2.circlepath"; case .scale: "arrow.up.left.and.arrow.down.right" } }
    var key: String { switch self { case .select: "Q"; case .move: "W"; case .rotate: "E"; case .scale: "R" } }
}

struct CameraCommand {
    enum Action { case home, frame(Bounds), front, right, top, toggleProjection }
    var id = UUID()
    var action: Action
}
