import SwiftUI
import MetalKit
import QuartzCore
import CoreText
import simd
import ResinroomCore

struct MetalViewport: NSViewRepresentable {
    @ObservedObject var workspace: Workspace
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.interfaceAccent) private var accent
    @Environment(\.interfaceSize) private var interfaceSize
    @AppStorage(ViewportPreferences.buildVolumeKey) private var showBuildVolume = false // Redraws when it's toggled.
    @AppStorage(ViewportPreferences.gridKey) private var showGrid = true
    @AppStorage(ViewportPreferences.gridSpacingKey) private var gridSpacing = 10.0
    var clipHeight: Float? = nil
    var sectionImage: CGImage? = nil
    /// The same layer, sharp, for part of the plate (`sectionDetailRect`, fractions of the plate). Drawn over the cut face.
    var sectionDetail: CGImage? = nil
    var sectionDetailRect: CGRect? = nil
    var previewSupports: [SupportPreviewCache.MeshInstance]? = nil
    var previewLift: Float = 0
    /// Parts moved in the cut view and the slice hasn't caught up: cut faces come from the parts, not the slice picture.
    var liveCut = false
    var reviewedObjects: Set<UUID> = []
    var contentInsets = NSEdgeInsets()
    var cutLayer: Int? = nil
    /// An opened print file has no parts to show, only its layers.
    var hidesObjects = false
    /// Prepare's layer cut: a click on the model or Escape goes back to editing; the arrow keys step layers.
    var onExitCut: (() -> Void)? = nil
    var onStepLayer: ((Int) -> Void)? = nil
    var onStepIssue: ((Int) -> Void)? = nil
    /// Issue marks on the model: a dot, or a small dot in a soft halo at the cut layer. Hovering one opens its callout.
    var issueMarks: [IssueMark] = []
    var issueMarksHidden = false
    var onSelectIssue: ((String) -> Void)? = nil
    var onToggleIssueMarks: (() -> Void)? = nil
    func makeNSView(context: Context) -> ViewportView {
        let view = ViewportView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.workspace = workspace
        view.installOrientationCube()
        do { view.renderer = try Renderer(view: view); view.delegate = view.renderer }
        catch {
            DispatchQueue.main.async { workspace.errorMessage = error.localizedDescription }
        }
        return view
    }
    func updateNSView(_ view: ViewportView, context: Context) {
        view.appearance = NSAppearance(named: colorScheme == .light ? .aqua : .darkAqua)
        // Cut at a layer, the parts stay selectable and editable; only an opened print file (no parts) is view-only.
        view.isCut = clipHeight != nil
        view.isSlicePreview = clipHeight != nil && hidesObjects
        let editingSupports = workspace.tool.editsPart && !hidesObjects
        view.onExitCut = onExitCut; view.onStepLayer = onStepLayer; view.onStepIssue = onStepIssue; view.onToggleIssueMarks = onToggleIssueMarks
        view.issueOverlay.cutLayer = clipHeight != nil ? cutLayer : nil
        view.issueOverlay.cutHeight = clipHeight
        view.issueOverlay.marks = issueMarks
        view.issueOverlay.isHidden = issueMarksHidden
        view.issueOverlay.onSelect = onSelectIssue
        view.contentInsets = contentInsets
        view.updateAccent(accent)
        if view.buildVolumeShown != showBuildVolume { view.buildVolumeShown = showBuildVolume; view.needsDisplay = true }
        if view.gridShown != "\(showGrid)\(gridSpacing)" { view.gridShown = "\(showGrid)\(gridSpacing)"; view.needsDisplay = true }
        view.interfaceSize = interfaceSize
        view.renderer?.setSlice(height: clipHeight,image: sectionImage,detail: sectionDetail,detailRect: sectionDetailRect)
        // While cut, supports show as sliced, except while editing them or while parts move (live cut), when the
        // supports that follow the parts show.
        let slicedSupports = clipHeight != nil && !editingSupports && !liveCut
        view.renderer?.liveCut = liveCut && clipHeight != nil
        // Editing supports: how they show, and for Dots, where each touches the part.
        let supportView = workspace.tool == .supports ? workspace.supportEditView : .seeThrough
        view.renderer?.supportView = supportView
        view.renderer?.supportDots = supportView.showsDots && workspace.showSupports ? workspace.supportPlacements.flatMap { placed in
            placed.plan.pillars.map { placed.display.apply(SIMD3<Float>($0.contactPoint - SIMD3(0, 0, placed.plan.lift))) }
        } : []
        view.renderer?.gizmoLocal = workspace.gizmoLocal
        view.renderer?.update(objects: hidesObjects ? [] : workspace.displayObjects, selection: hidesObjects ? [] : workspace.selection,
                              tool: hidesObjects || workspace.transformHidden ? .select : workspace.tool, command: workspace.cameraCommand,
                              supports: slicedSupports ? (previewSupports ?? []) : (workspace.showSupports ? workspace.supportMeshes : []),
                              plateDrop: slicedSupports ? previewLift : workspace.supportPreviewLift, reviewedObjects: reviewedObjects)
        view.refreshSupportPaint()
        view.updateCameraControls()
        view.orientationCube.tint = AppTheme.isNerv ? .warm : AppTheme.isUV ? .violet : AppTheme.isClay ? .clay : nil
        view.orientationCube.lightMode = colorScheme == .light && !AppTheme.isNerv
        RenderTrace.write("scene update objects=\(workspace.visibleObjects.count)")
        view.requestFrame()
    }
}

@MainActor
final class ViewportView: MTKView {
    /// Act on a click even when the window isn't key yet (another app was in front), as a viewport should.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private var frameQueued = false
    // Dock-file delivery/native sheets can leave paused MTKView invalidation dormant.
    // Coalesce explicit draws outside the current event/SwiftUI update transaction.
    func requestFrame() {
        guard !frameQueued else { return }
        frameQueued = true
        DispatchQueue.main.async { [weak self] in
            guard let self, self.frameQueued else { return }
            self.frameQueued = false
            guard self.window != nil, !self.isHidden else { return }
            self.draw()
        }
    }
    // AppKit can fulfill the request first, for example during a resize.
    fileprivate func frameStarted() { frameQueued = false }
    var renderer: Renderer?
    /// Viewing an opened print file: nothing to select or edit.
    var isSlicePreview = false
    /// Cut at a layer (Prepare's slice view or an opened file): Esc lifts the cut.
    var isCut = false
    var onExitCut: (() -> Void)?
    var onStepLayer: ((Int) -> Void)?
    var onStepIssue: ((Int) -> Void)?
    var onToggleIssueMarks: (() -> Void)?
    var contentInsets = NSEdgeInsets() {
        didSet {
            if oldValue.top != contentInsets.top || oldValue.left != contentInsets.left ||
               oldValue.bottom != contentInsets.bottom || oldValue.right != contentInsets.right { needsLayout = true }
        }
    }
    var interactionRect: NSRect {
        NSRect(x: contentInsets.left,y: contentInsets.bottom,
               width: max(1,bounds.width-contentInsets.left-contentInsets.right),
               height: max(1,bounds.height-contentInsets.top-contentInsets.bottom))
    }
    fileprivate let cameraDrag = RelativeMouseDrag()
    /// A left press that came while the middle or right button was navigating (a pen tip touching down mid-turn):
    /// it never selects or edits, and its drags keep navigating until it's released.
    private var leftLockedOut = false
    let orientationCube = OrientationCubeView(frame: .zero)
    fileprivate let transformOverlay = TransformGizmoOverlay(frame: .zero)
    let issueOverlay = IssueMarksOverlay(frame: .zero)
    /// While moving, turning or resizing: the guide lines and the value beside the pointer.
    private let transformGuide = TransformGuideOverlay(frame: .zero)
    /// Where the pointer is during a keyboard transform (G/R/S), for its guide line.
    private var modalPointer: NSPoint?
    private let selectionMarquee = SelectionMarqueeView(frame: .zero)
    private var navigationButtons: [CameraNavigationButton] = []
    private static let cameraToolbarTop: CGFloat = 92
    static let cameraButtonCenterFromRight: CGFloat = 54
    static func cameraControlsBottom(metrics: ViewportToolbarMetrics) -> CGFloat {
        cameraToolbarTop + metrics.height(for: CameraNavigationButton.Action.allCases.count)
    }
    var interfaceSize: InterfaceSize = .small {
        didSet {
            guard oldValue != interfaceSize else { return }
            navigationButtons.forEach { $0.setInterfaceSize(interfaceSize) }
            needsLayout = true
        }
    }
    func installOrientationCube() {
        transformOverlay.wantsLayer = true
        addSubview(transformOverlay)
        addSubview(issueOverlay)
        issueOverlay.clipsToBounds = true // Marks and lines stop at the 3D view instead of drawing over the panels.
        addSubview(transformGuide)
        transformGuide.clipsToBounds = true
        transformOverlay.clipsToBounds = true
        addSubview(selectionMarquee)
        orientationCube.viewport = self
        orientationCube.toolTip = "Drag to orbit. Click a face to align the camera. Right-click for all six views."
        orientationCube.setAccessibilityElement(true)
        orientationCube.setAccessibilityRole(.group)
        orientationCube.setAccessibilityLabel("Camera orientation cube")
        addSubview(orientationCube)
        for action in CameraNavigationButton.Action.allCases {
            let button = CameraNavigationButton(action: action, viewport: self)
            navigationButtons.append(button)
            addSubview(button)
        }
    }
    /// Redraw in the same screen update as a resize. Left to the next requested frame, the old picture shows
    /// stretched to the new size until something else draws (opening or collapsing a sidebar, moving the mouse).
    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize != frame.size
        super.setFrameSize(newSize)
        guard changed, window != nil, !isHidden, newSize.width >= 1, newSize.height >= 1 else { return }
        layoutSubtreeIfNeeded()
        draw()
    }
    override func layout() {
        super.layout()
        transformOverlay.frame = bounds
        issueOverlay.frame = bounds
        transformGuide.frame = bounds
        selectionMarquee.frame = bounds
        let content = interactionRect
        orientationCube.frame = NSRect(x: max(content.minX,content.maxX-90),y: max(content.minY,content.maxY-88),width: 72,height: 72)
        let metrics = ViewportToolbarMetrics(interfaceSize: interfaceSize)
        let left = max(content.minX, content.maxX - Self.cameraButtonCenterFromRight - metrics.width / 2)
        let top = content.maxY - Self.cameraToolbarTop - metrics.padding
        for (index, button) in navigationButtons.enumerated() {
            button.frame = NSRect(
                x: left + metrics.padding,
                y: top - metrics.buttonHeight - CGFloat(index) * (metrics.buttonHeight + metrics.spacing),
                width: metrics.buttonWidth, height: metrics.buttonHeight
            )
        }
    }
    var buildVolumeShown = false, gridShown = ""
    func updateAccent(_ accent: SIMD4<Float>) {
        renderer?.accent = accent
        // The drag-select box in the mode's selection colours (it used the old orange accent).
        // Light and NERV have no palette selection colour: their selection outline is the accent, so the box is too.
        let l = AppTheme.marqueeLinear ?? AppTheme.linearAccent(accent)
        func srgb(_ x: Float) -> CGFloat { CGFloat(x <= 0.0031308 ? x * 12.92 : 1.055 * pow(x, 1 / 2.4) - 0.055) }
        let color = NSColor(srgbRed: srgb(l.x), green: srgb(l.y), blue: srgb(l.z), alpha: 1)
        if selectionMarquee.accent != color { selectionMarquee.accent = color; selectionMarquee.needsDisplay = true }
    }
    func updateCameraControls() {
        navigationButtons.forEach { $0.updateXRay(enabled:workspace?.xrayEnabled ?? false) }
        navigationButtons.first(where: { $0.isProjection })?.updateProjection(orthographic: renderer?.camera.orthographic ?? false)
    }
    weak var workspace: Workspace?
    private var picking: Task<Void, Never>?
    private var drag: GizmoDrag?
    private var boxDrag: BoxDrag?
    private var stroke: SupportStroke?
    private var strokeFinishing = false
    private var supportClick: NSPoint?
    private var surfaceProbe: Task<Void,Never>?
    private var pendingProbe: (SceneObject,SIMD3<Float>,SIMD3<Float>)?
    private var backgroundNavigationActive = false
    private var navigationButton: NavigationButton?
    private var navigationAction: NavigationAction?
    private var orbitPivot: SIMD3<Float>?
    private var orbitPivotPick: Task<Void, Never>?
    private var middleSnapDelta = SIMD2<Float>.zero
    private var middleSnapped = false
    private struct ModalSession {
        var input: KeyboardTransform
        let starts: [UUID: Transform]
        let previousTool: TransformTool
        let previousMouseMoved: Bool
    }
    private var modal: ModalSession?
    private weak var modalWindow: NSWindow?
    private var shortcutMonitor: Any?, modalMonitor: Any?
    private var modalObservers: [NSObjectProtocol] = []
    override var acceptsFirstResponder: Bool { true }
    private var plateObserver: NSObjectProtocol?
    override func viewDidMoveToWindow() {
        // A different printer means a different plate: redraw it, and let plate checks run again.
        if plateObserver == nil {
            plateObserver = NotificationCenter.default.addObserver(forName: .plateChanged, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.workspace?.objectWillChange.send(); self?.requestFrame() }
            }
        }
        super.viewDidMoveToWindow()
        finishModal(confirm: false)
        if let shortcutMonitor { NSEvent.removeMonitor(shortcutMonitor); self.shortcutMonitor = nil }
        guard let window else { cameraDrag.finish(cancelled: true); return }
        shortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let handled = MainActor.assumeIsolated {
                guard let self, self.modal == nil, event.window === self.window,
                      !(self.window?.firstResponder is NSTextView) else { return false }
                if self.handleLayerKey(event) { return true }
                if self.handleToolShortcut(event) { return true }
                return self.handleTransformShortcut(event)
            }
            return handled ? nil : event
        }
        // AppKit otherwise selects the first editable sidebar field (Support Spacing).
        // Establish focus once on viewport attachment, not during subsequent scene updates.
        window.initialFirstResponder = self
        DispatchQueue.main.async { [weak self, weak window] in
            guard let self, let window, self.window === window else { return }
            window.makeFirstResponder(self)
        }
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) {
        guard drag == nil, boxDrag?.active != true, let renderer else { return }
        let point = convert(event.locationInWindow,from: nil)
        if workspace?.tool.editsPart == true, !isSlicePreview { updateSupportHover(point); return }
        let hovered = interactionRect.contains(point) ? renderer.hitGizmo(point: point,size: bounds.size) : nil
        if hovered != renderer.highlightedAxis { renderer.highlightedAxis = hovered; needsDisplay = true }
    }
    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        clearSupportHover()
    }
    /// Starts navigating if this button and the held keys do anything in the chosen preset. Blender's middle button always
    /// starts, because Option-middle snaps to a view side.
    private func beginNavigation(_ event: NSEvent, button: NavigationButton) -> Bool {
        let settings = NavigationSettings.shared, point = convert(event.locationInWindow,from: nil)
        let action = settings.preset.action(button: button, modifiers: Self.navigationModifiers(event))
        guard interactionRect.contains(point), drag == nil, modal == nil,
              action != nil || (settings.preset == .blender && button == .middle) else { return false }
        navigationButton = button; navigationAction = action ?? (settings.preset == .blender ? .orbit : nil)
        middleSnapDelta = .zero; middleSnapped = false
        window?.makeFirstResponder(self)
        prepareOrbitPivot(at: point)
        // The pointer stays visible and moves with the drag. (The camera buttons and view cube hide it instead; see
        // `RelativeMouseDrag`.)
        return true
    }
    private func endNavigation() {
        navigationButton = nil; navigationAction = nil
        orbitPivot = nil; orbitPivotPick?.cancel(); orbitPivotPick = nil
        middleSnapDelta = .zero; middleSnapped = false
    }
    private static func navigationModifiers(_ event: NSEvent) -> Int {
        let flags = event.modifierFlags
        return (flags.contains(.command) ? 1 : 0) + (flags.contains(.control) ? 2 : 0) + (flags.contains(.option) ? 4 : 0) + (flags.contains(.shift) ? 8 : 0)
    }
    /// Point under the pointer on the build plate plane when the ray hits it in front of the view within a reasonable
    /// radius, falling back to the camera-facing plane at the view centre (for edge-on side views or above-horizon sky).
    private func cursorPoint(_ point: NSPoint) -> SIMD3<Float>? {
        guard let renderer else { return nil }
        let (origin, direction) = renderer.ray(point: point, size: bounds.size), camera = renderer.camera
        if abs(direction.z) > 0.08 {
            let t = (renderer.plateZ - origin.z) / direction.z
            if t > 0 {
                let hit = origin + direction * t
                let reach = max(camera.distance * 3, simd_length(BuildPlate.size) * 1.5)
                if simd_distance(hit, camera.target) <= reach { return hit }
            }
        }
        let facing = simd_dot(direction, camera.back)
        guard abs(facing) > 1e-5 else { return nil }
        return origin + direction * (simd_dot(camera.target - origin, camera.back) / facing)
    }
    /// What a cursor-anchored drag turns or zooms around: the build-plate cursor point straight away, then the mesh
    /// surface there once it's found. Changing the pivot mid-drag doesn't move the view.
    private func prepareOrbitPivot(at point: NSPoint) {
        let nav = NavigationSettings.shared
        guard nav.zoomToCursor || nav.rotateAroundCursor, let renderer, let workspace else { return }
        orbitPivot = cursorPoint(point)
        let (origin, direction) = renderer.ray(point: point, size: bounds.size)
        let objects = workspace.displayObjects
        orbitPivotPick?.cancel()
        orbitPivotPick = Task { [weak self] in
            let worker = Task.detached(priority: .userInitiated) { try SupportEditing.surface(objects: objects, origin: origin, direction: direction)?.world }
            guard let hit = try? await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() }),
                  !Task.isCancelled else { return }
            self?.orbitPivot = hit
        }
    }
    private func navigationDragged(_ event: NSEvent, button: NavigationButton) {
        guard navigationButton == button else { return }
        // With two buttons down, both kinds of drag event can arrive: measuring from the pointer counts movement once.
        let motion = PointerMotion.delta(event, fromLocation: leftLockedOut)
        var dx = motion.x, dy = motion.y
        if cameraDrag.isActive {
            guard let delta = cameraDrag.delta(SIMD2(dx,dy)) else { return }
            dx = delta.x; dy = delta.y
        }
        guard let renderer else { return }
        let preset = NavigationSettings.shared.preset
        if let action = preset.action(button: button, modifiers: Self.navigationModifiers(event)) {
            navigationAction = action
        } else if preset == .blender, button == .middle, event.modifierFlags.contains(.option) {
            guard !middleSnapped else { return }
            middleSnapDelta += SIMD2(dx,dy)
            if let face = ViewCube.snapFace(yaw:renderer.camera.yaw,pitch:renderer.camera.pitch,drag:middleSnapDelta) {
                var camera = renderer.camera
                camera.yaw = face.angles.x; camera.pitch = face.angles.y; camera.orthographic = true
                renderer.camera = camera; middleSnapped = true
            }
            requestFrame(); return
        }
        middleSnapDelta = .zero; middleSnapped = false
        let nav = NavigationSettings.shared
        switch navigationAction {
        case .orbit: renderer.camera.orbit(dx:dx,dy:dy,around:nav.rotateAroundCursor ? orbitPivot : nil)
        case .pan: renderer.camera.pan(dx:dx,dy:dy,height:Float(interactionRect.height))
        case .zoom: renderer.camera.zoom(dy*0.00625, toward: nav.zoomToCursor ? orbitPivot : nil)
        case nil: break
        }
        requestFrame()
    }
    private func finishNavigation(button: NavigationButton) -> Bool {
        guard navigationButton == button else { return false }
        endNavigation()
        return true
    }
    override func otherMouseDown(with event: NSEvent) {
        PointerMotion.pressed(event)
        guard event.buttonNumber == 2, beginNavigation(event, button: .middle) else { super.otherMouseDown(with: event); return }
    }
    override func otherMouseDragged(with event: NSEvent) {
        if event.buttonNumber == 2 { navigationDragged(event, button: .middle) }
    }
    override func otherMouseUp(with event: NSEvent) {
        if event.buttonNumber == 2 { _ = finishNavigation(button: .middle) }
        else { super.otherMouseUp(with: event) }
    }
    override func rightMouseDown(with event: NSEvent) {
        PointerMotion.pressed(event)
        if !beginNavigation(event, button: .right) { super.rightMouseDown(with: event) }
    }
    override func rightMouseDragged(with event: NSEvent) { navigationDragged(event, button: .right) }
    /// Some tablet drivers send a pen's movement with a side button held as tablet events rather than drags.
    override func tabletPoint(with event: NSEvent) {
        if let navigationButton { navigationDragged(event, button: navigationButton) } else { super.tabletPoint(with: event) }
    }
    override func rightMouseUp(with event: NSEvent) {
        if !finishNavigation(button: .right) { super.rightMouseUp(with: event) }
    }
    override func mouseDown(with event: NSEvent) {
        PointerMotion.pressed(event)
        if let navigationButton, navigationButton != .left { leftLockedOut = true; return }
        let point = convert(event.locationInWindow,from: nil)
        guard interactionRect.contains(point) else { return }
        window?.makeFirstResponder(self)
        picking?.cancel()
        boxDrag = nil; selectionMarquee.rectangle = nil
        if beginNavigation(event, button: .left) { return }
        backgroundNavigationActive = event.modifierFlags.contains(.option)
        if backgroundNavigationActive { prepareOrbitPivot(at: point); return }
        if isSlicePreview { return } // An opened print file has nothing to select.
        guard let renderer, let workspace else { return }
        if workspace.tool.editsPart { beginSupportGesture(point,erase: event.modifierFlags.contains(.shift)); return }
        if workspace.busyMessage == nil, let axis = renderer.hitGizmo(point: point, size: bounds.size),
           !workspace.selection.isEmpty, let pivot = renderer.gizmoPivot {
            picking?.cancel()
            let starts = Dictionary(uniqueKeysWithValues: workspace.displaySelectedObjects.map { ($0.id, $0.transform) })
            // The axes are held where the drag started: in Local they'd otherwise turn with the part mid-drag.
            let frame = renderer.gizmoFrame
            drag = GizmoDrag(tool: workspace.tool, axis: axis, starts: starts, pivot: pivot, viewNormal: renderer.camera.back, frame: frame)
            renderer.dragFrame = frame
            // Compute before assigning: `drag?.reference = dragParameter(…)` holds write access to `drag`
            // while dragParameter reads it, which traps at runtime (exclusivity violation).
            let reference = dragParameter(point: point)
            drag?.reference = reference
            renderer.highlightedAxis = axis
            renderer.activeConstraint = axis
            // Turning or resizing: the gizmo stays where the drag started (the turn is measured about it), and moves to
            // where the part settled when the drag ends.
            if workspace.tool != .move { renderer.dragPivot = pivot }
            needsDisplay = true
            workspace.beginInteraction(); return
        }
        boxDrag = BoxDrag(start: point, end: point, extend: event.modifierFlags.contains(.shift), original: workspace.selection)
    }
    private func pickClick(at point: NSPoint, extend: Bool) {
        guard let renderer, let workspace else { return }
        let ray = renderer.ray(point: point, size: bounds.size), objects = workspace.displayObjects
        // Cut at a layer, what's above the cut isn't drawn, so a click passes through it to what is.
        let cut = renderer.clipHeight // Same space as the parts are drawn and picked in.
        picking?.cancel()
        picking = Task {
            // Exact triangle picking runs off the UI thread. A BVH is the next optimization.
            let worker = Task.detached(priority: .userInitiated) { () throws -> UUID? in
                var origin = ray.0
                for _ in 0..<64 {
                    guard let hit = try SupportEditing.surface(objects: objects, origin: origin, direction: ray.1) else { return nil }
                    guard let cut, hit.world.z > cut else { return hit.objectID }
                    origin = hit.world + ray.1 * 0.01
                }
                return nil
            }
            do {
                let id = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                guard !Task.isCancelled else { return }; workspace.select(id, extend: extend)
            } catch { /* A newer selection superseded this request. */ }
        }
    }
    override func mouseDragged(with event: NSEvent) {
        if leftLockedOut { if let navigationButton { navigationDragged(event, button: navigationButton) }; return }
        if navigationButton == .left { navigationDragged(event, button: .left); return }
        if stroke != nil { updateSupportHover(convert(event.locationInWindow, from: nil)) }
        else if drag != nil { updateDrag(point: convert(event.locationInWindow, from: nil), snap: event.modifierFlags.contains(.control),
                                          precision: event.modifierFlags.contains(.shift)) }
        else if event.modifierFlags.contains(.option), backgroundNavigationActive || boxDrag != nil {
            backgroundNavigationActive = true
            boxDrag = nil; selectionMarquee.rectangle = nil; navigate(event)
        } else if var box = boxDrag {
            box.end = convert(event.locationInWindow, from: nil)
            box.active = box.active || hypot(box.end.x-box.start.x,box.end.y-box.start.y) >= 4
            boxDrag = box
            if box.active { selectionMarquee.rectangle = box.rectangle.intersection(interactionRect) }
        }
    }
    override func mouseUp(with event: NSEvent) {
        if leftLockedOut { leftLockedOut = false; return }
        if finishNavigation(button: .left) { return }
        if backgroundNavigationActive { endNavigation() }
        backgroundNavigationActive = false
        if finishSupportGesture(convert(event.locationInWindow, from: nil)) { return }
        if drag != nil { finishDrag(); return }
        guard var box = boxDrag else { return }
        box.end = convert(event.locationInWindow, from: nil)
        box.active = box.active || hypot(box.end.x-box.start.x,box.end.y-box.start.y) >= 4
        boxDrag = nil; selectionMarquee.rectangle = nil
        guard box.active else { pickClick(at: box.start,extend: box.extend); return }
        guard let renderer, let workspace else { return }
        let rectangle = box.rectangle.intersection(interactionRect)
        guard !rectangle.isNull, !rectangle.isEmpty else { return }
        let objects = workspace.displayObjects, revision = workspace.plateRevision
        let matrix = renderer.viewProjection(size: bounds.size)
        let size = SIMD2(Float(bounds.width),Float(bounds.height))
        picking?.cancel()
        picking = Task {
            let worker = Task.detached(priority: .userInitiated) {
                try BoxSelection.select(objects: objects,viewProjection: matrix,viewport: size,
                                        from: SIMD2(Float(rectangle.minX),Float(rectangle.minY)),
                                        to: SIMD2(Float(rectangle.maxX),Float(rectangle.maxY)),
                                        isCancelled: { Task.isCancelled })
            }
            do {
                let ids = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                guard !Task.isCancelled, workspace.plateRevision == revision else { return }
                workspace.selection = box.extend ? box.original.union(ids) : ids
            } catch { /* A newer click, cancelled box, or geometry edit superseded this selection. */ }
        }
    }
    private func screenPoint(_ point: SIMD3<Float>) -> NSPoint? {
        renderer?.screen(point, size: bounds.size).map { NSPoint(x: CGFloat($0.x), y: CGFloat($0.y)) }
    }
    private func showGuide(_ guide: TransformGuideOverlay.Guide) { transformGuide.guide = guide }
    private func finishDrag() {
        guard drag != nil else { return }
        drag = nil; renderer?.dragPivot = nil; renderer?.dragFrame = nil; renderer?.activeConstraint = nil; transformGuide.guide = nil
        renderer?.highlightedAxis = nil; workspace?.endInteraction(); needsDisplay = true
    }
    /// Evaluate in a fixed world plane for the entire interaction (also in perspective).
    private func dragParameter(point: NSPoint) -> SIMD3<Float>? {
        guard let renderer, let drag, let handle = GizmoConstraint(rawValue: drag.axis) else { return nil }
        let (o,d) = renderer.ray(point: point,size: bounds.size)
        if drag.tool == .rotate {
            let normal = handle.axisIndex.map { drag.frame[$0] } ?? drag.viewNormal
            let denominator = simd_dot(d,normal)
            if abs(denominator) < 0.08, let axis = handle.axisIndex {
                return renderer.edgeOnRotationVector(point: point,pivot: drag.pivot,axis: axis,size: bounds.size)
            }
            guard abs(denominator) > 1e-4 else { return nil }
            let v = o+d*(simd_dot(drag.pivot-o,normal)/denominator)-drag.pivot
            return simd_length_squared(v) > 1e-8 ? v : nil
        }
        return handle.point(origin: o,direction: d,pivot: drag.pivot,viewNormal: drag.viewNormal,frame: drag.frame).map { $0-drag.pivot }
    }
    /// `snap` (Control): whole steps. `precision` (Shift): the pointer moves the part a tenth as far, from where Shift
    /// went down, as in Blender and Plasticity.
    private func updateDrag(point: NSPoint, snap: Bool, precision: Bool) {
        guard var drag, let workspace, let handle = GizmoConstraint(rawValue: drag.axis),
              let reference = drag.reference, let value = dragParameter(point: point) else { return }
        let update: (Transform) -> Transform
        let rate: Float = precision ? 0.1 : 1
        switch drag.tool {
        case .move:
            var pointer = value-reference
            if handle != .view { pointer = handle.constrain(pointer, in: drag.frame) }
            drag.moved += (pointer-drag.lastPointer)*rate; drag.lastPointer = pointer
            var delta = drag.moved
            // Whole millimetres along the gizmo's own axes.
            if snap { delta = drag.frame * (drag.frame.transpose * delta).rounded(.toNearestOrAwayFromZero) }
            update = { var t = $0; t.position += delta; return t }
            // Along one axis: how far, with its direction. A move in a plane or the view has no single value to show.
            if let axis = handle.axisIndex {
                showGuide(TransformGuideOverlay.Guide(label: InterfaceUnit.current.format(Double(simd_dot(delta, drag.frame[axis]))), pointer: point))
            } else { transformGuide.guide = nil }
        case .scale:
            let denominator = simd_length_squared(reference)
            guard denominator > 1e-6 else { return }
            let pointer = max(simd_dot(value,reference)/denominator,0.01)
            drag.factor = max(drag.factor+(pointer-drag.lastFactor)*rate,0.01); drag.lastFactor = pointer
            var factor = drag.factor
            if snap { factor = max((factor*20).rounded()/20,0.05) }
            if handle == .view {
                update = { $0.scaled(by: factor,about: drag.pivot) }
            } else {
                let factors = SIMD3<Float>(repeating: 1)+handle.mask*(factor-1)
                update = { $0.scaled(by: factors,along: drag.frame,about: drag.pivot) }
            }
            // A dashed line from the centre of the resize to the pointer: further out grows, closer in shrinks.
            showGuide(TransformGuideOverlay.Guide(label: TransformGuideOverlay.percent(factor), pointer: point,
                                                  center: screenPoint(drag.pivot), dashedToPointer: true))
        case .rotate:
            let normal = handle.axisIndex.map { drag.frame[$0] } ?? drag.viewNormal
            drag.accumulated += GizmoConstraint.signedAngle(from: drag.lastVector ?? reference,to: value,normal: normal)*rate
            drag.lastVector = value
            var angle = drag.accumulated
            if snap { let increment: Float = .pi/36; angle = (angle/increment).rounded()*increment }
            let rotation = simd_quatf(angle: angle,axis: normal)
            update = { $0.rotated(by: rotation,about: drag.pivot) }
            // A wedge in the ring's plane from where the turn started to where it is now, a dashed line to where it
            // started, and one out to the pointer.
            let sweep = max(-2 * .pi, min(2 * .pi, angle)), steps = max(8, Int(abs(sweep) / (.pi / 48)))
            let wedge = (0...steps).compactMap { i in
                screenPoint(drag.pivot + simd_quatf(angle: sweep * Float(i) / Float(steps), axis: normal).act(reference))
            }
            showGuide(TransformGuideOverlay.Guide(label: TransformGuideOverlay.degrees(angle), pointer: point,
                                                  center: screenPoint(drag.pivot), dashedToPointer: true, wedge: wedge))
        case .select, .supports, .holes: return
        }
        self.drag = drag
        workspace.previewDisplayed(drag.starts.mapValues(update), restOnPlate: drag.tool != .move)
    }
    // MARK: Supports tool
    private struct SupportStroke {
        let object: UUID, erase: Bool, kind: SupportEdits.PaintKind
        /// In the part's own coordinates.
        var centers: [SIMD3<Float>] = []
        var radius: Float
    }
    private func localScale(of object: SceneObject) -> Float {
        let m = object.transform.matrix
        return max((simd_length(m.columns.0)+simd_length(m.columns.1)+simd_length(m.columns.2))/3,1e-4)
    }
    /// The part's edits with any stroke in progress already applied.
    private func applied(_ stroke: SupportStroke?, to base: SupportEdits) -> SupportEdits {
        guard let stroke else { return base }
        var edits = base
        if stroke.erase { for center in stroke.centers { edits.erase(center: center,radius: stroke.radius) } }
        else { edits.paint(stroke.centers.map { .init(center: $0,radius: stroke.radius,kind: stroke.kind) }) }
        return edits
    }
    func refreshSupportPaint() {
        guard let renderer else { return }
        guard let workspace, workspace.tool.editsPart, !isSlicePreview, let id = workspace.supportEditTarget?.id,
              let object = workspace.displayObjects.first(where: { $0.id == id }), let base = object.supports?.edits else {
            renderer.setSupportPaint(object: nil,stamps: [])
            renderer.supportBrush = nil; renderer.hoveredSupport = nil
            return
        }
        guard workspace.tool == .supports else { renderer.setSupportPaint(object: id,stamps: []); return }
        let edits = applied(stroke?.object == id ? stroke : nil,to: base)
        let matrix = object.transform.matrix, scale = localScale(of: object)
        func display(_ p: SIMD3<Float>, _ radius: Float) -> SIMD4<Float> {
            let w = matrix*SIMD4(p,1); return SIMD4(w.x,w.y,w.z,radius*scale)
        }
        // Positive w tints red (no supports), negative w green (more supports).
        var stamps = edits.stamps.map { stamp in
            var value = display(stamp.center,stamp.radius)
            if stamp.kind == .moreSupports { value.w = -value.w }
            return value
        }
        stamps += edits.removed.map { display($0,SupportEdits.removedMarkRadius) }
        renderer.setSupportPaint(object: id,stamps: stamps)
    }
    private func beginSupportGesture(_ point: NSPoint, erase: Bool) {
        guard let workspace, workspace.busyMessage == nil else { return }
        if workspace.tool == .supports, let kind = workspace.supportAction.paint, let target = workspace.supportEditTarget, target.supports?.enabled == true {
            stroke = SupportStroke(object: target.id,erase: erase,kind: kind,
                                   radius: workspace.supportBrushRadius/localScale(of: target))
            updateSupportHover(point)
        } else {
            supportClick = point
        }
    }
    /// Returns false when no Supports tool gesture was under way.
    private func finishSupportGesture(_ point: NSPoint) -> Bool {
        // The tool can close mid-gesture, by a key or a button. What was under way is dropped.
        guard workspace?.tool.editsPart == true else {
            let active = stroke != nil || supportClick != nil
            stroke = nil; strokeFinishing = false; supportClick = nil
            return active
        }
        if stroke != nil {
            strokeFinishing = true
            // A probe still in flight can add the stroke's last stamp; it finishes the stroke itself.
            if surfaceProbe == nil { commitStroke() }
            return true
        }
        guard let start = supportClick else { return false }
        supportClick = nil
        if hypot(point.x-start.x,point.y-start.y) < 4 { supportClickAction(at: start) }
        return true
    }
    private func commitStroke() {
        guard let current = stroke else { return }
        stroke = nil; strokeFinishing = false
        guard !current.centers.isEmpty, workspace?.tool == .supports else { return }
        workspace?.editSupports(of: current.object) { [self] edits in edits = applied(current,to: edits) }
        refreshSupportPaint(); requestFrame()
    }
    private func cancelStroke() {
        stroke = nil; strokeFinishing = false; supportClick = nil
        clearSupportHover(); refreshSupportPaint()
    }
    private func clearSupportHover() {
        pendingProbe = nil
        renderer?.supportBrush = nil; renderer?.hoveredSupport = nil; requestFrame()
    }
    private func supportClickAction(at point: NSPoint) {
        guard let renderer, let workspace, workspace.busyMessage == nil else { return }
        let ray = renderer.ray(point: point,size: bounds.size)
        if workspace.tool == .holes {
            let objects = workspace.displayObjects, target = workspace.supportEditTarget?.id
            picking?.cancel()
            picking = Task {
                let worker = Task.detached(priority: .userInitiated) { try SupportEditing.surface(objects: objects,origin: ray.0,direction: ray.1) }
                do {
                    let hit = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                    guard !Task.isCancelled, workspace.tool == .holes, workspace.supportEditTarget?.id == target else { return }
                    guard let hit else { workspace.select(nil); return }
                    guard hit.objectID == target else { workspace.select(hit.objectID); return }
                    workspace.toggleHole(on: hit.objectID,at: hit.local,outward: hit.localNormal)
                } catch { /* A newer click superseded this one. */ }
            }
            return
        }
        // What's lit red is what goes: the hovered support, worked out the same way the hover was (by dot when dots are
        // showing, else by pillar), so a pillar between the pointer and a dot can't take the click.
        if workspace.supportAction == .remove, workspace.showSupports,
           let hit = renderer.hoveredSupport
               ?? (workspace.supportEditView.showsDots ? supportDot(at: point)
                   : SupportEditing.pillar(in: workspace.supportPlacements,origin: ray.0,direction: ray.1,tolerance: supportPickTolerance())) {
            workspace.removeSupport(hit)
            renderer.hoveredSupport = nil; requestFrame()
            return
        }
        let objects = workspace.displayObjects, target = workspace.supportEditTarget, action = workspace.supportAction
        picking?.cancel()
        picking = Task {
            let worker = Task.detached(priority: .userInitiated) { try SupportEditing.surface(objects: objects,origin: ray.0,direction: ray.1) }
            do {
                let hit = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                guard !Task.isCancelled else { return }
                guard let hit else { workspace.select(nil); return }
                // A click on another part selects it, as it does with the other tools.
                guard hit.objectID == target?.id else { workspace.select(hit.objectID); return }
                guard action == .add, target?.supports?.enabled == true else { return }
                if hit.canTakeSupport { workspace.addSupport(to: hit.objectID,at: hit.local) }
                else { workspace.supportToolNote = "Supports can't reach a surface that faces up." }
            } catch { /* A newer click superseded this one. */ }
        }
    }
    /// About 5 points on screen, so a thin support is still easy to click.
    private func supportPickTolerance() -> Float {
        guard let renderer, let target = workspace?.supportEditTarget ?? workspace?.displayObjects.first else { return 0.5 }
        return renderer.worldPerPoint(at: target.worldBounds.center,height: bounds.height)*5
    }
    private func updateSupportHover(_ point: NSPoint) {
        guard let renderer, let workspace, interactionRect.contains(point) || stroke != nil else { clearSupportHover(); return }
        let ray = renderer.ray(point: point,size: bounds.size)
        if workspace.tool == .supports, workspace.supportAction == .remove, stroke == nil {
            renderer.supportBrush = nil
            // With dots showing, the dot under the pointer is what a click deletes; otherwise the pillar it's over.
            renderer.hoveredSupport = !workspace.showSupports ? nil
                : workspace.supportEditView.showsDots ? supportDot(at: point)
                : SupportEditing.pillar(in: workspace.supportPlacements,origin: ray.0,direction: ray.1,tolerance: supportPickTolerance())
            requestFrame(); return
        }
        renderer.hoveredSupport = nil
        guard let target = workspace.supportEditTarget,
              workspace.tool == .holes ? target.adjustments.holes?.enabled == true : target.supports?.enabled == true,
              let object = workspace.displayObjects.first(where: { $0.id == target.id }) else {
            renderer.supportBrush = nil; requestFrame(); return
        }
        pendingProbe = (object,ray.0,ray.1)
        runSurfaceProbe()
    }
    /// The support whose contact dot is nearest the pointer on screen, within a few points. Dots are drawn through the
    /// part, so this doesn't test against it.
    private func supportDot(at point: NSPoint) -> SupportEditing.PillarHit? {
        guard let renderer, let workspace else { return nil }
        let pointer = SIMD2(Float(point.x),Float(point.y))
        var best: (Float,SupportEditing.PillarHit)?
        for (e,placed) in workspace.supportPlacements.enumerated() {
            let lift = placed.plan.lift
            for (i,p) in placed.plan.pillars.enumerated() {
                let contact = SIMD3<Float>(p.contactPoint-SIMD3(0,0,lift)), shown = placed.display.apply(contact)
                guard let screen = renderer.screen(shown,size: bounds.size) else { continue }
                let d = simd_distance(screen,pointer)
                guard d <= 9, d < (best?.0 ?? .infinity) else { continue }
                var hit = SupportEditing.PillarHit(entry: e,pillar: i,contact: placed.stored.apply(contact),
                                                   displayTop: placed.display.apply(SIMD3(Float(p.x),Float(p.y),Float(p.top-lift))),
                                                   displayBottom: placed.display.apply(SIMD3(Float(p.x),Float(p.y),Float(p.bottom-lift))),
                                                   radius: Float(p.shaftRadius ?? placed.plan.settings.pillarRadius))
                hit.displayKnee = p.head.map { placed.display.apply(SIMD3<Float>($0.knee-SIMD3(0,0,lift))) }
                hit.displayContact = shown
                best = (d,hit)
            }
        }
        return best?.1
    }
    /// Surface tests can be slow on big meshes, so only the newest pointer position is ever tested.
    private func runSurfaceProbe() {
        guard surfaceProbe == nil, let probe = pendingProbe else { return }
        pendingProbe = nil
        surfaceProbe = Task { [weak self] in
            let worker = Task.detached(priority: .userInitiated) { try? SupportEditing.surface(objects: [probe.0],origin: probe.1,direction: probe.2) }
            let hit = await worker.value
            guard let self else { return }
            self.surfaceProbe = nil
            self.handleSurfaceProbe(hit ?? nil)
            if self.strokeFinishing && self.pendingProbe == nil { self.commitStroke() }
            self.runSurfaceProbe()
        }
    }
    private func handleSurfaceProbe(_ hit: SupportEditing.SurfaceHit?) {
        guard let renderer, let workspace, workspace.tool.editsPart else { return }
        guard let hit else { renderer.supportBrush = nil; requestFrame(); return }
        if workspace.tool == .holes {
            guard let target = workspace.supportEditTarget, target.id == hit.objectID,
                  target.adjustments.holes?.enabled == true else {
                renderer.supportBrush = nil; requestFrame(); return
            }
            // Over a hole that's already there, a click removes it: its edge turns red and no new circle is shown.
            // Anywhere else, the circle shows where a new hole would go. Same test as the click itself.
            let scale = max(target.transform.scale,1e-4)
            if let hole = target.adjustments.holes?.items.first(where: { simd_distance($0.point,hit.local)*scale < $0.diameter/2 }) {
                // Measured from the point under the cursor, so it lands right whether or not the part is shown raised on its supports.
                let m = target.transform.matrix
                let offset = m*SIMD4(hole.point,1)-m*SIMD4(hit.local,1)
                renderer.supportBrush = SIMD4(hit.world+SIMD3(offset.x,offset.y,offset.z),hole.diameter/2)
                renderer.supportBrushColor = SIMD3(1,0.08,0.06)
            } else {
                renderer.supportBrush = SIMD4(hit.world,workspace.holeDiameter/2)
                renderer.supportBrushColor = SIMD3(0.1,0.75,1)
            }
            requestFrame(); return
        }
        let action = workspace.supportAction
        // The Add marker never shrinks below about 8 points on screen, so it's visible zoomed out.
        let radius = action.paint == nil ? max(0.8,renderer.worldPerPoint(at: hit.world,height: bounds.height)*8) : workspace.supportBrushRadius
        renderer.supportBrush = SIMD4(hit.world,radius)
        renderer.supportBrushColor = switch action {
        case .paintNone: SIMD3(1,0.08,0.06)
        case .paintMore: SIMD3(0.1,1,0.2)
        default: hit.canTakeSupport ? SIMD3(0.1,1,0.2) : SIMD3(0.7,0.7,0.7)
        }
        if var current = stroke, current.object == hit.objectID {
            // Fill the gap a fast drag leaves between two pointer samples.
            if let last = current.centers.last {
                let gap = simd_distance(last,hit.local), step = current.radius*0.5
                if gap >= step {
                    let count = gap <= current.radius*8 ? min(Int(gap/step),32) : 1
                    for i in 1...count { current.centers.append(last+(hit.local-last)*(Float(i)/Float(count))) }
                }
            } else {
                current.centers.append(hit.local)
            }
            stroke = current
            refreshSupportPaint()
        }
        requestFrame()
    }
    /// Arrow keys step layers while the 3D view has focus; Escape leaves a cut.
    private func handleLayerKey(_ event: NSEvent) -> Bool {
        guard let onStepLayer, window?.firstResponder === self, NSEvent.pressedMouseButtons == 0 else { return false }
        // Esc lifts the cut, unless a support or hole edit is under way: then it cancels that first.
        if event.keyCode == 53, isCut, workspace?.tool.editsPart != true || isSlicePreview, let onExitCut { onExitCut(); return true }
        let shortcuts = ShortcutSettings.shared
        if let onStepIssue {
            if shortcuts.matches(.nextIssue, event) { onStepIssue(1); return true }
            if shortcuts.matches(.previousIssue, event) { onStepIssue(-1); return true }
        }
        if isCut, shortcuts.matches(.toggleIssueMarks, event), let onToggleIssueMarks, !event.isARepeat { onToggleIssueMarks(); return true }
        if shortcuts.matches(.nextLayer, event) { onStepLayer(1); return true }
        if shortcuts.matches(.previousLayer, event) { onStepLayer(-1); return true }
        return false
    }
    /// Tool selection is separate from the G/R/S modal transforms.
    private func handleToolShortcut(_ event: NSEvent) -> Bool {
        if ShortcutSettings.shared.matches(.xray,event), !event.isARepeat {
            workspace?.xrayEnabled.toggle(); needsDisplay = true; return true
        }
        if ShortcutSettings.shared.matches(.gizmoAxes,event), !event.isARepeat, let workspace {
            workspace.gizmoLocal.toggle(); return true
        }
        let shortcuts = ShortcutSettings.shared
        guard shortcuts.matches(.cycleTool,event) || shortcuts.reverseCycle(event),
              !isSlicePreview, drag == nil, boxDrag == nil, !cameraDrag.isActive,
              NSEvent.pressedMouseButtons == 0, let workspace,
              workspace.busyMessage == nil else { return false }
        if event.isARepeat { return true }
        let next = workspace.tool.cycled(backward:shortcuts.reverseCycle(event))
        // Tool switching cancels an unfinished modal operation rather than committing it.
        finishModal(confirm: false)
        workspace.transformPanel = nil
        workspace.tool = next
        renderer?.highlightedAxis = nil; needsDisplay = true
        return true
    }
    private func modalOperation(_ event: NSEvent) -> KeyboardTransform.Operation? {
        let shortcuts = ShortcutSettings.shared
        if shortcuts.matches(.move,event) { return .move }
        if shortcuts.matches(.rotate,event) { return .rotate }
        if shortcuts.matches(.scale,event) { return .scale }
        return nil
    }
    /// First press opens numeric controls; the same key with its panel open starts motion.
    private func handleTransformShortcut(_ event: NSEvent) -> Bool {
        guard !isSlicePreview, drag == nil, boxDrag == nil, !cameraDrag.isActive,
              NSEvent.pressedMouseButtons == 0, let workspace,
              workspace.busyMessage == nil else { return false }
        if event.keyCode == 53, workspace.tool.editsPart {
            if !event.isARepeat { cancelStroke(); workspace.cancelSupportEdits() }
            return true
        }
        if event.keyCode == 36 || event.keyCode == 76, workspace.tool.editsPart {
            if !event.isARepeat { workspace.confirmSupportEdits() }
            return true
        }
        if event.keyCode == 53, workspace.tool != .select, !workspace.selection.isEmpty {
            if !event.isARepeat { workspace.transformPanel = nil }
            return true
        }
        guard !workspace.selectedObjects.isEmpty else {
            // With nothing selected the keys still pick the tool, ready for the next selection.
            guard let operation = modalOperation(event) else { return false }
            if !event.isARepeat { workspace.tool = operation == .move ? .move : (operation == .rotate ? .rotate : .scale) }
            return true
        }
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if let axis = ["x","y","z"].firstIndex(of:key), workspace.tool.isTransform, !workspace.transformHidden,
           event.modifierFlags.intersection([.command,.control,.option]).isEmpty {
            if event.isARepeat { return true }
            let operation: KeyboardTransform.Operation = workspace.tool == .move ? .move : (workspace.tool == .rotate ? .rotate : .scale)
            return beginModal(operation,axis:axis,excluding:event.modifierFlags.contains(.shift))
        }
        guard let operation = modalOperation(event) else { return false }
        if event.isARepeat { return true }
        let tool: TransformTool = operation == .move ? .move : (operation == .rotate ? .rotate : .scale)
        // The tool already in use starts straight away; another tool's key switches to it first.
        if !workspace.transformHidden, workspace.tool == tool || workspace.transformPanel == tool { return beginModal(operation) }
        picking?.cancel()
        workspace.tool = tool
        workspace.transformPanel = tool
        renderer?.highlightedAxis = nil
        window?.makeFirstResponder(self)
        needsDisplay = true
        return true
    }
    @discardableResult
    private func beginModal(_ operation: KeyboardTransform.Operation,axis: Int? = nil,excluding: Bool = false) -> Bool {
        guard modal == nil, drag == nil, boxDrag == nil, !cameraDrag.isActive, !isSlicePreview,
              NSEvent.pressedMouseButtons == 0, let workspace,
              workspace.busyMessage == nil, !workspace.selectedObjects.isEmpty, let renderer, let window else { return false }
        picking?.cancel()
        guard let pivot = SceneObject.pivot(of: workspace.displaySelectedObjects),
              let center = renderer.screen(pivot,size: bounds.size) else { return false }
        let point = convert(window.mouseLocationOutsideOfEventStream,from: nil)
        modalPointer = point
        var input = KeyboardTransform(operation: operation,pivot: pivot,right: renderer.camera.right,up: renderer.camera.up,
                                      worldPerPoint: renderer.worldPerPoint(at: pivot,height: bounds.height),
                                      start: SIMD2(Float(point.x),Float(point.y)),center: center)
        input.lengthScale = 1 / InterfaceUnit.current.perMillimeter // A typed move is in the units shown.
        if let axis { input.lock(axis:axis,excluding:excluding) }
        modal = ModalSession(input: input,starts: Dictionary(uniqueKeysWithValues: workspace.displaySelectedObjects.map { ($0.id,$0.transform) }),previousTool: workspace.tool,previousMouseMoved: window.acceptsMouseMovedEvents)
        modalWindow = window; window.acceptsMouseMovedEvents = true
        workspace.beginInteraction()
        workspace.instantTransformActive = true
        workspace.tool = operation == .move ? .move : (operation == .rotate ? .rotate : .scale)
        workspace.transformPanel = workspace.tool
        renderer.highlightedAxis = 6
        if operation != .move { renderer.dragPivot = pivot } // Held while turning or resizing, as with a gizmo drag.
        window.makeFirstResponder(self)
        modalMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved,.leftMouseDown,.leftMouseDragged,.rightMouseDown,.keyDown,.flagsChanged,.scrollWheel,.otherMouseDown,.otherMouseDragged,.otherMouseUp,.magnify]) { [weak self] event in
            let handled = MainActor.assumeIsolated { self?.handleModal(event) ?? false }
            return handled ? nil : event
        }
        for (name,object) in [(NSApplication.willResignActiveNotification,nil as AnyObject?),
                              (NSWindow.didResignKeyNotification,window), (NSWindow.willCloseNotification,window)] {
            modalObservers.append(NotificationCenter.default.addObserver(forName: name,object: object,queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.finishModal(confirm: false) }
            })
        }
        updateModal(modifiers: []); return true
    }
    private func handleModal(_ event: NSEvent) -> Bool {
        guard modal != nil else { return false }
        switch event.type {
        case .mouseMoved, .leftMouseDragged:
            let point = convert(event.locationInWindow,from: nil)
            modalPointer = point
            modal?.input.movePointer(to: SIMD2(Float(point.x),Float(point.y)),precision: event.modifierFlags.contains(.shift))
        case .leftMouseDown:
            let point = convert(event.locationInWindow,from: nil)
            modal?.input.movePointer(to: SIMD2(Float(point.x),Float(point.y)),precision: event.modifierFlags.contains(.shift))
            updateModal(modifiers: event.modifierFlags)
            finishModal(confirm: true); return true
        case .rightMouseDown: finishModal(confirm: false); return true
        case .keyDown:
            if event.modifierFlags.contains(.command),modalOperation(event) == nil,
               !ShortcutSettings.shared.matches(.cycleTool,event),!ShortcutSettings.shared.reverseCycle(event) { finishModal(confirm: false); return false }
            if event.keyCode == 53 { finishModal(confirm: false); return true }
            if event.keyCode == 36 || event.keyCode == 76 { finishModal(confirm: true); return true }
            if handleToolShortcut(event) { return true }
            let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
            if event.isARepeat, ["x","y","z"].contains(key) || modalOperation(event) != nil { return true }
            if let axis = ["x","y","z"].firstIndex(of: key),event.modifierFlags.intersection([.command,.control,.option]).isEmpty { modal?.input.lock(axis: axis,excluding: event.modifierFlags.contains(.shift)) }
            else if modalOperation(event) == modal?.input.operation {
                // The tool key returns an axis/plane-constrained transform to screen space/uniform.
                if let constraint = modal?.input.constraint, constraint != .view {
                    modal?.input.lock(axis:constraint.rawValue%3,excluding:constraint.rawValue >= 3)
                }
            }
            else if event.keyCode == 51 || event.keyCode == 117 {
                if modal?.input.numericText.isEmpty == false { modal?.input.numericText.removeLast() }
            } else if key.count == 1, let char = key.first, "0123456789.,-+".contains(char), let text = modal?.input.numericText, text.count < 32 {
                if char == "-" || char == "+" {
                    modal?.input.numericText = char == "-" ? (text.hasPrefix("-") ? String(text.dropFirst()) : "-"+text) : text.replacingOccurrences(of: "-",with: "")
                } else if char == "." || char == "," {
                    if !text.contains(".") { modal?.input.numericText += "." }
                } else { modal?.input.numericText.append(char) }
            }
        case .flagsChanged: break
        default: return true // Keep camera reference fixed while transforming.
        }
        updateModal(modifiers: event.modifierFlags); return true
    }
    private func updateModal(modifiers: NSEvent.ModifierFlags) {
        guard let modal, let workspace else { return }
        let valid = modal.input.applying(to: modal.starts,snapping: modifiers.contains(.control))
        if let valid { workspace.previewDisplayed(valid, restOnPlate: modal.input.operation != .move) }
        let names = ["X","Y","Z","YZ","XZ","XY","View"]
        workspace.transformReadout = valid == nil ? nil : modal.input.value(snapping:modifiers.contains(.control))
        if let readout = workspace.transformReadout, let pointer = modalPointer {
            let center = screenPoint(modal.input.pivot)
            switch readout {
            case .move(let delta):
                if let axis = modal.input.constraint.axisIndex {
                    showGuide(.init(label: InterfaceUnit.current.format(Double(simd_dot(delta, GizmoConstraint.axis(axis)))), pointer: pointer))
                } else { transformGuide.guide = nil }
            case .rotate(let radians):
                // The same wedge as turning with the gizmo, out to that axis's ring: from the side the pointer started
                // on to where the turn is now.
                var wedge: [NSPoint] = []
                if let start = modal.input.rotationStart, let renderer {
                    let normal = modal.input.rotationNormal, pivot = modal.input.pivot
                    let reference = simd_normalize(start)*renderer.rotationRingRadius(axis: modal.input.constraint.axisIndex,
                                                                                     at: pivot, size: bounds.size)
                    let sweep = max(-2 * .pi, min(2 * .pi, radians)), steps = max(8, Int(abs(sweep) / (.pi / 48)))
                    wedge = (0...steps).compactMap { i in
                        screenPoint(pivot + simd_quatf(angle: sweep * Float(i) / Float(steps), axis: normal).act(reference))
                    }
                }
                showGuide(.init(label: TransformGuideOverlay.degrees(radians), pointer: pointer, center: center,
                                dashedToPointer: true, wedge: wedge))
            case .scale(let factor):
                showGuide(.init(label: TransformGuideOverlay.percent(factor), pointer: pointer, center: center, dashedToPointer: true))
            }
        } else { transformGuide.guide = nil }
        workspace.transformConstraint = names[modal.input.constraint.rawValue]
        workspace.transformMask = modal.input.constraint.mask
        renderer?.highlightedAxis = modal.input.constraint.rawValue
        renderer?.activeConstraint = modal.input.constraint.rawValue
        needsDisplay = true
    }
    private func finishModal(confirm: Bool) {
        guard let modal else { return }
        if confirm {
            guard let transforms = modal.input.applying(to: modal.starts,snapping: NSEvent.modifierFlags.contains(.control)) else { NSSound.beep(); return }
            workspace?.previewDisplayed(transforms, restOnPlate: modal.input.operation != .move)
        }
        self.modal = nil; modalPointer = nil; transformGuide.guide = nil
        workspace?.instantTransformActive = false
        workspace?.transformReadout = nil
        modalWindow?.acceptsMouseMovedEvents = modal.previousMouseMoved; modalWindow = nil
        if let modalMonitor { NSEvent.removeMonitor(modalMonitor); self.modalMonitor = nil }
        for observer in modalObservers { NotificationCenter.default.removeObserver(observer) }; modalObservers.removeAll()
        if !confirm { workspace?.previewDisplayed(modal.starts) }
        workspace?.endInteraction()
        workspace?.tool = modal.previousTool
        renderer?.highlightedAxis = nil; renderer?.dragPivot = nil; renderer?.activeConstraint = nil
        needsDisplay = true
    }
    private func navigate(_ event: NSEvent) {
        guard let renderer else { return }
        let motion = PointerMotion.delta(event), nav = NavigationSettings.shared
        if event.modifierFlags.contains(.shift) { renderer.camera.pan(dx: motion.x, dy: motion.y, height: Float(interactionRect.height)) }
        else if event.modifierFlags.contains(.control) || event.modifierFlags.contains(.command) { renderer.camera.zoom(motion.y*0.00625, toward: nav.zoomToCursor ? orbitPivot : nil) }
        else { renderer.camera.orbit(dx: motion.x, dy: motion.y, around: nav.rotateAroundCursor ? orbitPivot : nil) }
    }
    override func selectAll(_ sender: Any?) { workspace?.selectAll() } // ⌘A while the viewport has focus.
    override func scrollWheel(with event: NSEvent) {
        guard interactionRect.contains(convert(event.locationInWindow,from: nil)) else { return }
        let nav = NavigationSettings.shared
        let direction: Float = nav.invertScrollZoom ? 1 : -1
        let target = nav.zoomToCursor ? cursorPoint(convert(event.locationInWindow,from: nil)) : nil
        renderer?.camera.zoom(direction*Float(event.scrollingDeltaY)*(event.hasPreciseScrollingDeltas ? 0.005 : 0.08),
                              toward: target)
    }
    override func magnify(with event: NSEvent) {
        guard interactionRect.contains(convert(event.locationInWindow,from: nil)) else { return }
        let target = NavigationSettings.shared.zoomToCursor ? cursorPoint(convert(event.locationInWindow,from: nil)) : nil
        renderer?.camera.zoom(-Float(event.magnification), toward: target)
    }
    override func keyDown(with event: NSEvent) {
        if modal != nil { _ = handleModal(event); return }
        if handleToolShortcut(event) { return }
        if handleTransformShortcut(event) { return }
        if cameraDrag.isActive, event.keyCode == 53 { cameraDrag.finish(cancelled: true); return }
        if !isSlicePreview, drag == nil, boxDrag == nil {
            if ShortcutSettings.shared.matches(.deleteSelection,event) {
                picking?.cancel(); workspace?.deleteFromKeyboard(); return
            }
            if ShortcutSettings.shared.matches(.duplicate,event) {
                picking?.cancel(); workspace?.duplicateFromKeyboard(); return
            }
        }
        let shortcuts = ShortcutSettings.shared
        if shortcuts.matches(.frame,event) { workspace?.frameSelection(); return }
        if shortcuts.matches(.cameraFront,event) { renderer?.camera.yaw = 0; renderer?.camera.pitch = 0; needsDisplay = true; return }
        if shortcuts.matches(.cameraRight,event) { renderer?.camera.yaw = .pi/2; renderer?.camera.pitch = 0; needsDisplay = true; return }
        if shortcuts.matches(.cameraTop,event) { renderer?.camera.pitch = .pi/2-0.001; needsDisplay = true; return }
        if shortcuts.matches(.projection,event) { renderer?.camera.orthographic.toggle(); needsDisplay = true; return }
        switch event.charactersIgnoringModifiers {
        case "\u{1b}":
            if boxDrag != nil { boxDrag = nil; selectionMarquee.rectangle = nil; picking?.cancel() }
            else if let drag { workspace?.previewDisplayed(drag.starts); finishDrag() } else { picking?.cancel(); super.keyDown(with: event) }
        default: super.keyDown(with: event)
        }
    }
}

// MARK: Pointer motion
/// How far the pointer moved in a drag event, in points with y down, as `NSEvent.deltaX` and `deltaY` report it.
/// A pen on a tablet places the pointer absolutely, and its events' deltas can be zero, so a pen's movement is measured
/// from where the pointer is.
@MainActor
enum PointerMotion {
    private static var last: NSPoint?
    /// Call on each press, so a drag measures from where it started. A press while another app is in front also
    /// brings Resinroom forward: the viewport takes clicks through to a background window, which otherwise leaves
    /// the other app active for the whole drag.
    static func pressed(_ event: NSEvent) {
        last = NSEvent.mouseLocation
        if !NSApp.isActive { NSApp.activate() }
        if let window = event.window, !window.isKeyWindow { window.makeKeyAndOrderFront(nil) }
    }
    static func delta(_ event: NSEvent, fromLocation: Bool = false) -> SIMD2<Float> {
        guard fromLocation || isTablet(event) else { return SIMD2(Float(event.deltaX), Float(event.deltaY)) }
        let now = NSEvent.mouseLocation
        defer { last = now }
        guard let last else { return .zero }
        return SIMD2(Float(now.x - last.x), Float(last.y - now.y))
    }
    static func isTablet(_ event: NSEvent) -> Bool {
        switch event.type {
        case .tabletPoint: true
        // `subtype` may only be read on mouse events.
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .rightMouseDragged,
             .otherMouseDown, .otherMouseUp, .otherMouseDragged, .mouseMoved: event.subtype == .tabletPoint
        default: false
        }
    }
}

// MARK: Relative camera drag
/// One foreground relative-mouse session across all viewports. System calls happen only
/// in response to a real user press; an injectable driver supports offscreen lifecycle tests.
@MainActor
fileprivate final class RelativeMouseDrag {
    struct Driver {
        var associate: (Bool) -> Bool
        var hide: () -> Void
        var show: () -> Void
        static var system: Driver {
            Driver(associate: { CGAssociateMouseAndMouseCursorPosition($0 ? 1 : 0) == .success },
                   hide: { NSCursor.hide() },show: { NSCursor.unhide() })
        }
    }
    // Keep an active session alive until an explicit release/lifecycle cancellation.
    private static var active: RelativeMouseDrag?
    private let driver: Driver
    private let observeLifecycle: Bool
    private var observers: [NSObjectProtocol] = []
    private var monitor: Any?
    private var completion: ((Bool) -> Void)?
    private var pending = SIMD2<Float>.zero
    /// The pointer was decoupled and hidden, and must be restored at the end.
    private var captured = false
    private(set) var isActive = false
    private(set) var hasDragged = false
    init(driver: Driver? = nil,observeLifecycle: Bool = true) {
        self.driver = driver ?? .system; self.observeLifecycle = observeLifecycle
    }
    @discardableResult
    /// A pen on a tablet places the pointer absolutely, so it can't be decoupled from it: with `tablet`, the pointer
    /// stays visible and moves with the pen.
    func begin(window: NSWindow?,buttonNumber:Int = 0,tablet: Bool = false,completion: @escaping (Bool) -> Void) -> Bool {
        Self.active?.finish(cancelled: true)
        if !tablet {
            guard driver.associate(false) else { return false }
            driver.hide()
        }
        captured = !tablet; isActive = true; hasDragged = false; pending = .zero
        self.completion = completion; Self.active = self
        if observeLifecycle {
            let center = NotificationCenter.default
            for (name,object) in [(NSApplication.willResignActiveNotification,nil as AnyObject?),
                                  (NSApplication.willTerminateNotification,nil),
                                  (NSWindow.didResignKeyNotification,window),
                                  (NSWindow.willCloseNotification,window)] {
                observers.append(center.addObserver(forName: name,object: object,queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.finish(cancelled: true) }
                })
            }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseUp,.rightMouseUp,.otherMouseUp,.keyDown]) { [weak self] event in
                let consumed = MainActor.assumeIsolated {
                    guard let self, self.isActive else { return false }
                    if (event.type == .leftMouseUp || event.type == .rightMouseUp || event.type == .otherMouseUp), event.buttonNumber == buttonNumber { self.finish(cancelled: false) }
                    else if event.type == .keyDown, event.keyCode == 53 { self.finish(cancelled: true); return true }
                    return false
                }
                return consumed ? nil : event
            }
        }
        return true
    }
    /// Total movement sets the click/drag threshold; subsequent motion is purely relative.
    func delta(_ delta: SIMD2<Float>) -> SIMD2<Float>? {
        guard isActive, delta.x.isFinite, delta.y.isFinite else { return nil }
        if !hasDragged {
            pending += delta
            guard simd_length(pending) > 3 else { return nil }
            hasDragged = true
            return pending
        }
        return delta
    }
    func finish(cancelled: Bool) {
        guard isActive else { return }
        isActive = false
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        for observer in observers { NotificationCenter.default.removeObserver(observer) }; observers.removeAll()
        if captured { _ = driver.associate(true); driver.show(); captured = false }
        if Self.active === self { Self.active = nil }
        let callback = completion; completion = nil
        callback?(cancelled)
    }
}
// MARK: Camera navigation buttons
/// Navigation controls belong to the viewport so Prepare and 3D Preview behave alike.
@MainActor
private final class CameraNavigationButton: NSButton {
    /// Act on a click even when the window isn't key yet (another app was in front), as a viewport should.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    enum Action: CaseIterable { case zoom, pan, focus, projection, xray }
    var isProjection: Bool { navigationAction == .projection }
    private let navigationAction: Action
    private weak var viewport: ViewportView?
    private var hoverArea: NSTrackingArea?
    private var hovered = false
    private var interfaceSize = InterfaceSize.small
    private var baseIcon: NSImage?

    init(action: Action, viewport: ViewportView) {
        navigationAction = action
        self.viewport = viewport
        super.init(frame: .zero)
        title = ""
        isBordered = false
        imagePosition = .imageOnly
        contentTintColor = AppTheme.textColor.withAlphaComponent(0.7)
        let symbol: String
        let label: String
        switch action {
        case .zoom: symbol = "plus.magnifyingglass"; label = "Zoom — drag up or down; click to zoom in"
        case .pan: symbol = "hand.raised"; label = "Pan — drag to move the camera"
        case .focus: symbol = "viewfinder"; label = "Focus selected parts (all parts if none selected)"
        case .xray: symbol = "square.stack.3d.up"; label = "Toggle X-Ray (Option Z)"
        case .projection: symbol = "square.grid.3x3"; label = "Switch to orthographic view"
        }
        image = action == .xray ? Self.xrayIcon(active:false) : (action == .projection ? Self.projectionIcon(orthographic: false) : NSImage(systemSymbolName: symbol, accessibilityDescription: label))
        symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
        if action == .pan, let source = image?.withSymbolConfiguration(symbolConfiguration!) {
            let flipped = NSImage(size: source.size, flipped: false) { rect in
                let transform = NSAffineTransform()
                transform.translateX(by: rect.width, yBy: 0)
                transform.scaleX(by: -1, yBy: 1)
                transform.concat()
                source.draw(in: rect)
                return true
            }
            flipped.isTemplate = true
            image = flipped
        }
        if action == .focus, let source = image?.withSymbolConfiguration(symbolConfiguration!) {
            let focused = NSImage(size: source.size, flipped: false) { rect in
                source.draw(in: rect)
                let diameter = min(rect.width,rect.height)*0.46
                let circle = NSBezierPath(ovalIn: NSRect(x: rect.midX-diameter/2,y: rect.midY-diameter/2,
                                                        width: diameter,height: diameter))
                circle.lineWidth = 1.3
                NSColor.black.setStroke(); circle.stroke()
                return true
            }
            focused.isTemplate = true
            image = focused
        }
        baseIcon = action == .zoom ? image?.withSymbolConfiguration(symbolConfiguration!) : image
        toolTip = label
        setAccessibilityLabel(label)
        target = self
        self.action = #selector(activate)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.activeAlways,.inVisibleRect],owner:self,userInfo:nil)
        addTrackingArea(area); hoverArea = area
        hovered = window.map { bounds.contains(convert($0.mouseLocationOutsideOfEventStream,from:nil)) } ?? false
        updateIconTint()
    }
    override func mouseEntered(with event: NSEvent) { hovered = true; updateIconTint() }
    override func mouseExited(with event: NSEvent) { hovered = false; updateIconTint() }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateIconTint()
    }

    private func updateIconTint() {
        if navigationAction == .xray { updateXRay(enabled:viewport?.workspace?.xrayEnabled ?? false); return }
        contentTintColor = AppTheme.textColor.withAlphaComponent(hovered ? 1 : 0.7)
        needsDisplay = true
    }

    private static func xrayIcon(active:Bool) -> NSImage {
        let image = NSImage(size:NSSize(width:24,height:24),flipped:false) { _ in
            let rim = NSBezierPath(ovalIn:NSRect(x:2,y:2,width:20,height:20))
            NSColor.black.setStroke(); rim.lineWidth = 1.2
            if active { rim.setLineDash([2,1.8],count:2,phase:0) }
            rim.stroke()
            let glint = NSBezierPath()
            glint.move(to:NSPoint(x:5,y:12))
            glint.curve(to:NSPoint(x:13.5,y:19),controlPoint1:NSPoint(x:5,y:17.5),controlPoint2:NSPoint(x:9,y:20))
            glint.curve(to:NSPoint(x:5,y:12),controlPoint1:NSPoint(x:9,y:17.5),controlPoint2:NSPoint(x:6.5,y:15))
            NSColor.black.setFill(); glint.fill()
            return true
        }
        return scaledIcon(image, by: 12.5 / 17.0)
    }
    private static func scaledIcon(_ source: NSImage, by ratio: CGFloat) -> NSImage {
        let size = NSSize(width: source.size.width * ratio, height: source.size.height * ratio)
        let scaled = NSImage(size: size, flipped: false) { rect in
            source.draw(in: rect)
            return true
        }
        scaled.isTemplate = true
        return scaled
    }

    func setInterfaceSize(_ size: InterfaceSize) {
        interfaceSize = size
        updateIconSize()
    }

    private func updateIconSize() {
        guard let baseIcon else { return }
        image = interfaceSize == .small ? baseIcon : Self.scaledIcon(baseIcon, by: (14 + interfaceSize.extra) / 14)
    }

    private var xrayActive = false
    func updateXRay(enabled:Bool) {
        guard navigationAction == .xray else { return }
        if xrayActive != enabled {
            xrayActive = enabled
            baseIcon = Self.xrayIcon(active: enabled)
            updateIconSize()
        }
        contentTintColor = AppTheme.textColor.withAlphaComponent(hovered ? 1:0.7)
        setAccessibilityValue(enabled ? "On":"Off")
    }
    func updateProjection(orthographic: Bool) {
        guard navigationAction == .projection else { return }
        let label = orthographic ? "Switch to perspective view" : "Switch to orthographic view"
        guard toolTip != label else { return }
        baseIcon = Self.projectionIcon(orthographic: orthographic)
        updateIconSize()
        toolTip = label
        setAccessibilityLabel(label)
    }
    /// Matching line grids: square in orthographic mode, receding trapezoid in perspective mode.
    private static func projectionIcon(orthographic: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 22, height: 22), flipped: false) { _ in
            func point(_ u: CGFloat, _ t: CGFloat) -> NSPoint {
                let v = orthographic ? t : 2*t/(1+t)
                let left: CGFloat = orthographic ? 3 : 2+4*v
                let right: CGFloat = orthographic ? 19 : 20-4*v
                return NSPoint(x: left+(right-left)*u, y: 3+16*v)
            }
            let grid = NSBezierPath()
            grid.lineWidth = 1.3
            for i in 0...3 {
                let t = CGFloat(i)/3
                grid.move(to: point(t,0)); grid.line(to: point(t,1))
                grid.move(to: point(0,t)); grid.line(to: point(1,t))
            }
            NSColor.black.setStroke(); grid.stroke()
            return true
        }
        return scaledIcon(image, by: 14.0 / 17.0)
    }
    @objc private func activate() {
        guard let viewport, let workspace = viewport.workspace else { return }
        viewport.window?.makeFirstResponder(viewport)
        switch navigationAction {
        case .zoom: viewport.renderer?.camera.zoom(-0.15)
        case .pan: break // Pan is a continuous drag interaction.
        case .focus:
            let bounds = workspace.selectionBounds ?? (workspace.visibleObjects.isEmpty ? nil : Bounds(points: workspace.displayObjects.flatMap { [$0.worldBounds.minimum, $0.worldBounds.maximum] }))
            if let bounds { workspace.cameraCommand = .init(action: .frame(bounds)) }
        case .xray: workspace.xrayEnabled.toggle()
        case .projection: viewport.renderer?.camera.orthographic.toggle()
        }
        viewport.needsDisplay = true
    }
    override func mouseDown(with event: NSEvent) {
        guard navigationAction == .zoom || navigationAction == .pan else { super.mouseDown(with: event); return }
        guard let viewport, let window else { return }
        window.makeFirstResponder(viewport)
        highlight(true)
        PointerMotion.pressed(event)
        let captured = viewport.cameraDrag.begin(window: window, tablet: PointerMotion.isTablet(event)) { [weak self, weak viewport] cancelled in
            guard let self else { return }
            self.highlight(false)
            if !cancelled, viewport?.cameraDrag.hasDragged == false, self.navigationAction == .zoom { self.activate() }
        }
        if !captured { highlight(false) }
    }
    override func mouseDragged(with event: NSEvent) {
        guard navigationAction == .zoom || navigationAction == .pan,
              let viewport, let renderer = viewport.renderer,
              let delta = viewport.cameraDrag.delta(PointerMotion.delta(event)) else { return }
        switch navigationAction {
        case .zoom: renderer.camera.zoom(delta.y*0.00375)
        case .pan: renderer.camera.pan(dx: delta.x,dy: delta.y,height: Float(viewport.interactionRect.height))
        default: return
        }
        viewport.needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        guard navigationAction == .zoom || navigationAction == .pan else { super.mouseUp(with: event); return }
        viewport?.cameraDrag.finish(cancelled: false)
    }

}

private struct BoxDrag: Sendable {
    let start: NSPoint
    var end: NSPoint
    let extend: Bool
    let original: Set<UUID>
    var active = false
    var rectangle: NSRect {
        NSRect(x: min(start.x,end.x),y: min(start.y,end.y),width: abs(end.x-start.x),height: abs(end.y-start.y))
    }
}

@MainActor
private final class SelectionMarqueeView: NSView {
    var rectangle: NSRect? { didSet { needsDisplay = true } }
    var accent = NSColor(AppTheme.accentColor(AppTheme.defaultAccent))
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        guard let rectangle, !rectangle.isEmpty else { return }
        accent.withAlphaComponent(0.12).setFill(); NSBezierPath(rect: rectangle).fill()
        accent.setStroke()
        let border = NSBezierPath(rect: rectangle.insetBy(dx: 0.5,dy: 0.5))
        border.lineWidth = 1; border.stroke()
    }
}

private struct GizmoDrag {
    let tool: TransformTool
    let axis: Int
    let starts: [UUID: Transform] // Every selected object's transform when the drag began.
    let pivot: SIMD3<Float>
    let viewNormal: SIMD3<Float>
    /// The gizmo's axes (columns) when the drag began: the plate's, or in Local the part's own.
    let frame: simd_float3x3
    var reference: SIMD3<Float>?
    var lastVector: SIMD3<Float>?
    var accumulated: Float = 0
    /// Moving and resizing add up step by step, so Shift slows what comes next without jumping back.
    var lastPointer = SIMD3<Float>(repeating: 0), moved = SIMD3<Float>(repeating: 0)
    var lastFactor: Float = 1, factor: Float = 1
}

/// What a move, turn or resize looks like while it happens: for a resize, a dashed line from its centre to the pointer;
/// for a turn with the gizmo, a wedge from where it started to where it is now; and (Viewport › Show Transform Values)
/// the amount beside the pointer, white on a dark tab. Draws only; clicks go through.
final class TransformGuideOverlay: NSView {
    struct Guide {
        var label: String
        var pointer: NSPoint
        var center: NSPoint? = nil
        var dashedToPointer = false
        /// Screen points along the arc, from the start of the turn to now.
        var wedge: [NSPoint] = []
    }
    var guide: Guide? { didSet { needsDisplay = true } }
    static func degrees(_ radians: Float) -> String {
        (Double(radians) * 180 / .pi).formatted(.number.precision(.fractionLength(1))) + "°"
    }
    static func percent(_ factor: Float) -> String {
        (Double(factor) * 100).formatted(.number.precision(.fractionLength(0...1))) + "%"
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        guard let guide, let context = NSGraphicsContext.current?.cgContext else { return }
        let ink = AppTheme.textColor
        func dashed(_ from: NSPoint, _ to: NSPoint) {
            let path = NSBezierPath(); path.move(to: from); path.line(to: to)
            path.lineWidth = 1.2; path.setLineDash([5, 4], count: 2, phase: 0)
            ink.withAlphaComponent(0.85).setStroke(); path.stroke()
        }
        if let center = guide.center {
            if guide.wedge.count > 1 {
                let wedge = NSBezierPath(); wedge.move(to: center)
                guide.wedge.forEach { wedge.line(to: $0) }; wedge.close()
                ink.withAlphaComponent(0.12).setFill(); wedge.fill()
                let arc = NSBezierPath(); arc.move(to: guide.wedge[0]); guide.wedge.dropFirst().forEach { arc.line(to: $0) }
                arc.lineWidth = 1; ink.withAlphaComponent(0.5).setStroke(); arc.stroke()
                dashed(center, guide.wedge[0])
            }
            if guide.dashedToPointer { dashed(center, guide.pointer) }
            let dot = NSBezierPath(ovalIn: NSRect(x: center.x - 2.5, y: center.y - 2.5, width: 5, height: 5))
            ink.withAlphaComponent(0.85).setFill(); dot.fill()
        }
        guard UserDefaults.standard.object(forKey: ViewportPreferences.transformValuesKey) as? Bool ?? true else { return }
        let text = NSAttributedString(string: guide.label, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.white])
        let size = text.size(), box = NSSize(width: ceil(size.width) + 12, height: ceil(size.height) + 6)
        // Below and to the right of the pointer, kept inside the view.
        var origin = NSPoint(x: guide.pointer.x + 16, y: guide.pointer.y - 16 - box.height)
        origin.x = min(max(origin.x, 4), bounds.maxX - box.width - 4); origin.y = min(max(origin.y, 4), bounds.maxY - box.height - 4)
        let rect = NSRect(origin: origin, size: box)
        context.saveGState()
        NSColor.black.withAlphaComponent(0.6).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).fill()
        text.draw(at: NSPoint(x: rect.minX + 6, y: rect.minY + 3))
        context.restoreGState()
    }
}

struct IssueMark: Equatable {
    let id: String
    /// A dot on the model. Nil for checks drawn only at the cut, as lines on the plate.
    var point: SIMD3<Float>?
    let isError: Bool
    let title: String
    let advice: String
    let layers: ClosedRange<Int>?
    var outline: [[SIMD2<Float>]] = []
    var dashed = false
    var anchor: SIMD2<Float>? = nil
}

/// Issue marks over the 3D view, placed in the same screen update as each frame so they stay glued to the model.
/// A mark is a small dot; hovering highlights it and opens its callout; clicking goes to it. When the model is cut at
/// a mark's layer it's a small dot in a see-through halo, so what's at the spot stays visible;
/// marks above the cut are hidden with the part they sit on.
final class IssueMarksOverlay: NSView {
    var marks: [IssueMark] = [] { didSet { if marks != oldValue { needsDisplay = true } } }
    var cutLayer: Int? {
        didSet {
            guard cutLayer != oldValue else { return }
            needsDisplay = true
            // Stepping layers can take a mark out from under a resting pointer.
            if let hovered, !shown.contains(where: { $0.id == hovered }) { self.hovered = nil }
        }
    }
    var cutHeight: Float?
    var onSelect: ((String) -> Void)?
    private var positions: [String: NSPoint] = [:]
    private var outlines: [String: [[NSPoint]]] = [:]
    private var hovered: String? { didSet { if hovered != oldValue { needsDisplay = true } } }
    private static let radius: CGFloat = 6

    override var isOpaque: Bool { false }
    override var isFlipped: Bool { false }

    private var shown: [IssueMark] {
        guard let cutLayer else { return marks.filter { $0.point != nil } }
        return marks.filter { $0.point != nil ? ($0.layers?.lowerBound ?? 0) <= cutLayer : atCut($0) }
    }
    /// Back to front: the hovered mark last, so its white edge is never under a neighbour.
    private var stacked: [IssueMark] { let marks = shown; return marks.filter { $0.id != hovered } + marks.filter { $0.id == hovered } }
    private func atCut(_ mark: IssueMark) -> Bool { cutLayer.map { mark.layers?.contains($0) == true } ?? false }

    func place(_ project: (SIMD3<Float>) -> SIMD2<Float>?) {
        func screen(_ p: SIMD3<Float>) -> NSPoint? { project(p).map { NSPoint(x: CGFloat($0.x), y: CGFloat($0.y)) } }
        var next: [String: NSPoint] = [:], lines: [String: [[NSPoint]]] = [:]
        for mark in shown {
            if let point = mark.point { next[mark.id] = screen(point); continue }
            guard let z = cutHeight else { continue }
            lines[mark.id] = mark.outline.map { $0.compactMap { screen(SIMD3($0.x, $0.y, z)) } }
            if let anchor = mark.anchor { next[mark.id] = screen(SIMD3(anchor.x, anchor.y, z)) }
        }
        if next != positions || lines != outlines { positions = next; outlines = lines; needsDisplay = true }
    }

    private func mark(at point: NSPoint) -> IssueMark? {
        stacked.reversed().first { mark in
            guard let p = positions[mark.id], bounds.contains(p) else { return false }
            return hypot(p.x - point.x, p.y - point.y) <= Self.radius + 4
        }
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, let superview else { return nil }
        return mark(at: convert(point, from: superview)) == nil ? nil : self
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self))
    }
    override func mouseMoved(with event: NSEvent) {
        hovered = mark(at: convert(event.locationInWindow, from: nil))?.id // The 3D view tracks its own hover.
    }
    override func mouseExited(with event: NSEvent) { hovered = nil }
    override func mouseDown(with event: NSEvent) {
        if let mark = mark(at: convert(event.locationInWindow, from: nil)) { onSelect?(mark.id) }
    }
    override func resetCursorRects() {}

    private func color(_ mark: IssueMark) -> NSColor { mark.isError ? .systemRed : AppTheme.warningNS }

    override func draw(_ dirtyRect: NSRect) {
        let visible = stacked
        for mark in visible {
            if mark.point == nil {
                for line in outlines[mark.id] ?? [] where line.count > 1 {
                    let path = NSBezierPath(); path.move(to: line[0]); line.dropFirst().forEach { path.line(to: $0) }
                    path.lineCapStyle = .round; path.lineJoinStyle = .round
                    if mark.dashed { path.setLineDash([6, 5], count: 2, phase: 0) }
                    let width: CGFloat = mark.id == hovered ? 3 : 2
                    NSColor.black.withAlphaComponent(0.5).setStroke(); path.lineWidth = width + 2; path.stroke()
                    color(mark).setStroke(); path.lineWidth = width; path.stroke()
                }
            }
            guard let p = positions[mark.id] else { continue } // Marks made of lines have one at their anchor to hover.
            let isHovered = mark.id == hovered
            func circle(_ radius: CGFloat) -> NSBezierPath {
                NSBezierPath(ovalIn: NSRect(x: p.x - radius, y: p.y - radius, width: 2 * radius, height: 2 * radius))
            }
            if atCut(mark) {
                let halo = circle(isHovered ? 12 : 8.5)
                color(mark).withAlphaComponent(isHovered ? 0.4 : 0.35).setFill(); halo.fill()
                if isHovered { NSColor.white.setStroke(); halo.lineWidth = 2; halo.stroke() }
                color(mark).setFill(); circle(isHovered ? 4 : 3).fill()
            } else {
                color(mark).setFill(); circle(isHovered ? 7.5 : Self.radius).fill()
                if isHovered {
                    let edge = circle(8.5)
                    NSColor.white.setStroke(); edge.lineWidth = 2.4; edge.stroke()
                }
            }
        }
        if let open = visible.first(where: { $0.id == hovered }), let p = positions[open.id] { drawCallout(open, at: p) }
    }

    /// Title and advice in a card only as wide as its text. The mark carries the colour.
    private func drawCallout(_ mark: IssueMark, at anchor: NSPoint) {
        let horizontal: CGFloat = 12, vertical: CGFloat = 8, lineGap: CGFloat = 1
        let limit = NSSize(width: 200, height: 400)
        let title = NSAttributedString(string: mark.title, attributes: [
            .font: NSFont.systemFont(ofSize: 12.5, weight: .medium), .foregroundColor: NSColor.labelColor])
        let body = NSAttributedString(string: mark.advice, attributes: [
            .font: NSFont.systemFont(ofSize: 11.5), .foregroundColor: NSColor.secondaryLabelColor])
        let titleSize = title.boundingRect(with: limit, options: [.usesLineFragmentOrigin]).size
        let bodySize = body.boundingRect(with: limit, options: [.usesLineFragmentOrigin]).size
        let textWidth = ceil(max(titleSize.width, bodySize.width))
        let width = textWidth + 2 * horizontal
        let height = ceil(titleSize.height) + lineGap + ceil(bodySize.height) + 2 * vertical
        var origin = NSPoint(x: anchor.x + 20, y: anchor.y - height / 2)
        if origin.x + width > bounds.maxX - 8 { origin.x = anchor.x - 20 - width }
        origin.x = max(bounds.minX + 8, origin.x)
        origin.y = min(max(bounds.minY + 8, origin.y), bounds.maxY - height - 8)
        let box = NSRect(origin: origin, size: NSSize(width: width, height: height))
        let shape = NSBezierPath(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), xRadius: 12.5, yRadius: 12.5)
        NSColor(AppTheme.panelBackground).setFill(); shape.fill()
        NSColor(AppTheme.propertySeparator).setStroke(); shape.lineWidth = 1; shape.stroke()
        let textX = box.minX + horizontal
        title.draw(with: NSRect(x: textX, y: box.maxY - vertical - ceil(titleSize.height), width: textWidth, height: ceil(titleSize.height)),
                   options: [.usesLineFragmentOrigin])
        body.draw(with: NSRect(x: textX, y: box.minY + vertical, width: textWidth, height: ceil(bodySize.height)),
                  options: [.usesLineFragmentOrigin])
    }
}

// MARK: Antialiased transform drawing
private enum ViewportAxisPalette {
    // The orientation cube and transform tools share these exact AppKit colors.
    static let colors = [NSColor(calibratedRed: 0.96,green: 0.29,blue: 0.30,alpha: 1),
                         NSColor(calibratedRed: 0.40,green: 0.76,blue: 0.35,alpha: 1),
                         NSColor(calibratedRed: 0.29,green: 0.58,blue: 0.92,alpha: 1)]
}
fileprivate struct GizmoDrawing {
    let points: [NSPoint]
    let closed: Bool
    let color: NSColor
    let lineWidth: CGFloat
    var fill: NSColor? = nil
    var path: NSBezierPath {
        let path = NSBezierPath()
        if let first = points.first {
            path.move(to: first)
            for point in points.dropFirst() { path.line(to: point) }
            if closed { path.close() }
        }
        path.lineWidth = lineWidth
        path.lineJoinStyle = .miter
        path.miterLimit = 8
        path.lineCapStyle = .round
        return path
    }
    func draw() {
        let path = path
        if let fill { fill.setFill(); path.fill() }
        if lineWidth > 0 { color.setStroke(); path.stroke() }
    }
    /// Intersect an infinite screen-space axis with the exposed viewport, including offscreen pivots.
    static func axisLine(origin: NSPoint,direction: NSPoint,rect: NSRect) -> [NSPoint]? {
        guard !rect.isEmpty, [origin.x,origin.y,direction.x,direction.y].allSatisfy({ $0.isFinite }) else { return nil }
        let length = hypot(direction.x,direction.y)
        guard length > 1e-6 else { return nil } // Axis viewed end-on has no visible line.
        let d = NSPoint(x:direction.x/length,y:direction.y/length)
        var low = -CGFloat.infinity, high = CGFloat.infinity
        for (p,v,minimum,maximum) in [(origin.x,d.x,rect.minX,rect.maxX),(origin.y,d.y,rect.minY,rect.maxY)] {
            if abs(v) < 1e-8 {
                if p < minimum || p > maximum { return nil }
            } else {
                let a = (minimum-p)/v, b = (maximum-p)/v
                low = max(low,min(a,b)); high = min(high,max(a,b))
            }
        }
        guard low <= high, low.isFinite, high.isFinite else { return nil }
        return [NSPoint(x:origin.x+d.x*low,y:origin.y+d.y*low),
                NSPoint(x:origin.x+d.x*high,y:origin.y+d.y*high)]
    }
    static func convexHull(_ points: [NSPoint]) -> [NSPoint] {
        let sorted = points.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        func cross(_ a: NSPoint,_ b: NSPoint,_ c: NSPoint) -> CGFloat {
            (b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x)
        }
        func half(_ values: [NSPoint]) -> [NSPoint] {
            var result: [NSPoint] = []
            for p in values {
                while result.count >= 2 && cross(result[result.count-2],result[result.count-1],p) <= 0 { result.removeLast() }
                result.append(p)
            }
            return result
        }
        return Array(half(sorted).dropLast())+Array(half(Array(sorted.reversed())).dropLast())
    }
}
@MainActor
fileprivate final class TransformGizmoOverlay: NSView {
    var drawings: [GizmoDrawing] = [] {
        didSet {
            // Only repaint the old/new handle area, rather than the entire Retina viewport.
            let dirty = (oldValue+drawings).reduce(NSRect.null) {
                $0.union($1.path.bounds.insetBy(dx: -$1.lineWidth-2,dy: -$1.lineWidth-2))
            }
            if !dirty.isNull { setNeedsDisplay(dirty.intersection(bounds)) }
        }
    }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.shouldAntialias = true
        for drawing in drawings { drawing.draw() }
    }
}
// MARK: Camera
struct Camera {
    var target = SIMD3<Float>(0,0,20)
    var distance: Float = 330
    var yaw: Float = 0.65
    var pitch: Float = 0.65
    var orthographic = true
    var eye: SIMD3<Float> { target+distance*SIMD3(sin(yaw)*cos(pitch),-cos(yaw)*cos(pitch),sin(pitch)) }
    var back: SIMD3<Float> { simd_normalize(eye-target) }
    var right: SIMD3<Float> { simd_normalize(simd_cross(SIMD3(0,0,1),back)) }
    var up: SIMD3<Float> { simd_cross(back,right) }
    /// With a pivot, that point keeps its place on screen and the view turns around it.
    mutating func orbit(dx: Float, dy: Float, around pivot: SIMD3<Float>? = nil) {
        let offset = pivot.map { SIMD3(simd_dot($0-target,right),simd_dot($0-target,up),simd_dot($0-target,back)) }
        yaw -= dx*0.007; pitch = min(.pi/2-0.001,max(-.pi/2+0.001,pitch+dy*0.007))
        if let pivot, let offset { target = pivot-(right*offset.x+up*offset.y+back*offset.z) }
    }
    /// See-through whenever the view is from below. In orthographic mode the eye is only a zoom distance,
    /// so what counts is the view direction, not where the eye happens to be.
    func plateOpacity(at plateZ:Float) -> Float { (orthographic ? back.z < 0 : eye.z < plateZ) ? 0.25:1 }
    /// As far as zooming out goes: the whole plate stays comfortably in view, whatever size the printer is.
    static var maximumZoomDistance: Float { simd_length(BuildPlate.size)*3 }
    /// Framing an oversized part can start beyond the limit; zooming just can't go further out from there.
    /// Toward a point, that point keeps its place on screen.
    mutating func zoom(_ delta: Float, toward point: SIMD3<Float>? = nil) {
        let before = distance
        distance = min(max(Self.maximumZoomDistance,distance),max(1,distance*exp(delta)))
        if let point { target = point+(target-point)*(distance/before) }
    }
    mutating func pan(dx: Float, dy: Float, height: Float) { target += (-right*dx+up*dy)*(distance*0.9/max(height,1)) }
    private static let nearFraction: Float = 0.025
    /// Fit the selection in camera space, with 9% margin on each viewport edge (`fill` 0.82).
    mutating func frame(_ bounds: Bounds, aspect: Float, fill: Float = 0.82) {
        let aspect = max(aspect,0.01)
        let r = right, u = up, b = back
        let center = bounds.center
        let corners = [bounds.minimum.x,bounds.maximum.x].flatMap { x in
            [bounds.minimum.y,bounds.maximum.y].flatMap { y in
                [bounds.minimum.z,bounds.maximum.z].map { SIMD3<Float>(x,y,$0)-center }
            }
        }
        var fitted: Float = 1
        let tangent: Float = tan(45 * .pi/360)
        for point in corners {
            let x = abs(simd_dot(point,r)), y = abs(simd_dot(point,u)), z = simd_dot(point,b)
            if orthographic {
                fitted = max(fitted,max(x/aspect,y)/(0.45*fill))
            } else {
                // End-on slender parts can fill the frame while crossing the near plane.
                fitted = max(fitted,z+max(x/aspect,y)/(tangent*fill),z/(1-Self.nearFraction)+0.01)
            }
        }
        target = center
        distance = fitted
    }
    func matrix(aspect: Float) -> simd_float4x4 {
        let r = right, u = up, b = back, e = eye
        let view = simd_float4x4(columns: (SIMD4(r.x,u.x,b.x,0), SIMD4(r.y,u.y,b.y,0), SIMD4(r.z,u.z,b.z,0), SIMD4(-simd_dot(r,e),-simd_dot(u,e),-simd_dot(b,e),1)))
        // The contact shader reconstructs adjacent pixels from float depth. Keep the near plane
        // proportional to zoom and far enough out to resolve subpixel slopes on Retina displays.
        let near: Float = max(0.01,distance*Self.nearFraction), far: Float = max(1000,distance*10)
        let projection: simd_float4x4
        if orthographic {
            let h = distance*0.45
            // Nothing is really "behind" an orthographic camera: zooming in must not cut through the scene.
            let front = -far
            projection = simd_float4x4(columns: (SIMD4(1/(h*aspect),0,0,0), SIMD4(0,1/h,0,0), SIMD4(0,0,1/(front-far),0), SIMD4(0,0,front/(front-far),1)))
        } else {
            let y: Float = 1/tan(45 * .pi/360)
            projection = simd_float4x4(columns: (SIMD4(y/aspect,0,0,0), SIMD4(0,y,0,0), SIMD4(0,0,far/(near-far),-1), SIMD4(0,0,near*far/(near-far),0)))
        }
        return projection*view
    }
}

private struct Vertex { var position: SIMD3<Float> }
private enum StudioMaterial {
    static let cavityDarkness: Float = 0
    static let edgeHighlight: Float = 0
    static let cavityRadius: Float = 0
    static let contactLine: Float = 0.5
    static let lineWidth: Float = 1.2
    static let specular: Float = 2
    static let highlightWidth: Float = 1.8
    static let fillLight: Float = 1
}

private struct Uniforms {
    var viewProjection: simd_float4x4
    var model: simd_float4x4
    var color: SIMD4<Float>
    var options: SIMD4<Float> // x: 0 = lit mesh, 1 = unlit, 2 = analytic plate grid
    var accent: SIMD4<Float> = .zero
    var gridColor = SIMD4<Float>(0.083,0.083,0.083,1)
    var edgeColor = SIMD4<Float>(0.18,0.18,0.18,1)
    var backgroundTop = SIMD4<Float>(0,0,0,1)
    var paint = SIMD4<Float>.zero // xyz: brush ring colour, w: stamp count
    var brush = SIMD4<Float>.zero // xyz: ring centre in world space, w: radius (0 = none)
    var holes = SIMD4<Float>.zero // x: cylinder count
    var plate = SIMD4<Float>(BuildPlate.size.x, BuildPlate.size.y, 0, 0) // x, y: plate size in mm
}
private struct GPUMesh { var vertices: MTLBuffer; var indices: MTLBuffer; var count: Int }
private struct GPURods { var buffer: MTLBuffer; var count: Int }

/// Shared unit frustum (10-sided capped cylinder from z=0 to z=1, radius 1) for GPU-instanced supports.
private func makeUnitFrustum(device: MTLDevice, sides: Int = 10) -> GPUMesh? {
    var vertices: [SIMD3<Float>] = []
    vertices.reserveCapacity(sides * 2 + 2)
    for z: Float in [0, 1] {
        for k in 0..<sides {
            let a = Float(k) / Float(sides) * 2 * .pi
            vertices.append(SIMD3(cos(a), sin(a), z))
        }
    }
    let botCenter = UInt32(vertices.count); vertices.append(SIMD3(0, 0, 0))
    let topCenter = UInt32(vertices.count); vertices.append(SIMD3(0, 0, 1))
    var indices: [UInt32] = []
    indices.reserveCapacity(sides * 12)
    let topStart = UInt32(sides)
    for k in 0..<UInt32(sides) {
        let n = (k + 1) % UInt32(sides)
        indices += [k, n, topStart + n, k, topStart + n, topStart + k]
        indices += [botCenter, n, k]
        indices += [topCenter, topStart + k, topStart + n]
    }
    guard let vb = device.makeBuffer(bytes: vertices, length: vertices.count * MemoryLayout<SIMD3<Float>>.stride),
          let ib = device.makeBuffer(bytes: indices, length: indices.count * MemoryLayout<UInt32>.stride) else { return nil }
    return GPUMesh(vertices: vb, indices: ib, count: indices.count)
}

// Only one temporary clustering table at a time, including multi-file imports.
private actor MotionIndexBuilder {
    func indices(for mesh: Mesh) throws -> [UInt32]? {
        try MotionPreview.indices(for: mesh)
    }
}

@MainActor
final class Renderer: NSObject, MTKViewDelegate {
    /// The cut face, in each mode's own colour (cyan in Dark and Light, green in NERV).
    private var sliceFaceColor: SIMD4<Float> { AppTheme.viewportPalette["cut"] ?? AppTheme.linearAccent(accent) }
    /// Supports' and pad's grazing-angle lift, so the pad reads against the plate at low angles.
    let supportFresnel: Float = 0.3
    var camera = Camera() {
        didSet {
            // Perspective or orthographic is kept between launches: the app opens the way it was last used.
            if camera.orthographic != oldValue.orthographic { UserDefaults.standard.set(camera.orthographic, forKey: ViewportPreferences.orthographicKey) }
            beginMotion()
            view?.requestFrame()
            RenderTrace.write("camera changed")
            view?.orientationCube.setAngles(yaw: camera.yaw, pitch: camera.pitch)
            view?.updateCameraControls()
            view?.workspace?.cameraState = camera; view?.workspace?.cameraStateCommand = lastCommand
        }
    }
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private var xray: XRayGPU?
    private let pipeline: MTLRenderPipelineState
    private let instancedPipeline: MTLRenderPipelineState
    private let selectionPipeline: MTLRenderPipelineState
    private let instancedSelectionPipeline: MTLRenderPipelineState
    private let selectionCutPipeline: MTLRenderPipelineState
    private let cutCapPipeline: MTLRenderPipelineState
    private let instancedCutCapPipeline: MTLRenderPipelineState
    private let unitFrustum: GPUMesh
    /// Set while parts have moved in the cut view and the slice picture hasn't caught up: cut faces come from the parts.
    var liveCut = false
    private let outlinePipeline: MTLRenderPipelineState
    private let cavityPipeline: MTLRenderPipelineState
    private let antialiasPipeline: MTLRenderPipelineState
    /// 405 nm's finishing pass (uvFragment): antialiasing plus a violet bloom, used instead of the antialias pass there.
    private let uvPipeline: MTLRenderPipelineState
    /// 405 nm's bloom: the scene's bright parts at half size (bloomBrightFragment), then blurred across and down
    /// (bloomBlurFragment) between two half-size textures.
    private let bloomBrightPipeline: MTLRenderPipelineState
    private let bloomBlurPipeline: MTLRenderPipelineState
    private var bloomTextures: [MTLTexture] = []
    private var shadedScene: MTLTexture?
    private var frameScene: MTLTexture?
    private let backgroundPipeline: MTLRenderPipelineState
    private let selectionDepth: MTLDepthStencilState
    private let dotPipeline: MTLRenderPipelineState
    private var selectionTexture: MTLTexture?
    private let depth: MTLDepthStencilState
    private var cache: [UUID: GPUMesh] = [:]
    private let motionBuilder = MotionIndexBuilder()
    private var motionJobs: [UUID: Task<Void, Never>] = [:]
    private var motionMeshes: [UUID: GPUMesh] = [:]
    private var denseScene = false
    private var motionEnd: Task<Void, Never>?

    private func beginMotion() {
        guard denseScene else { return }
        motionEnd?.cancel()
        motionEnd = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(140)) } catch { return }
            guard !Task.isCancelled, let self else { return }
            self.motionEnd = nil
            self.view?.requestFrame()
        }
    }

    private func prepareMotionMeshes() {
        let visible = Set(objects.map { $0.mesh.id })
        for (id, job) in motionJobs where !visible.contains(id) {
            job.cancel()
            motionJobs[id] = nil
            motionMeshes[id] = nil
        }
        for object in objects {
            let mesh = object.mesh, id = mesh.id
            guard mesh.triangleCount >= MotionPreview.minimumTriangles, cache[id] != nil,
                  motionJobs[id] == nil else { continue }
            // Keep completed jobs as markers, including meshes that did not
            // simplify. Ordinary SwiftUI refreshes must not restart this work.
            motionJobs[id] = Task(priority: .utility) { [weak self, motionBuilder] in
                guard let indices = try? await motionBuilder.indices(for: mesh),
                      !Task.isCancelled, let self, let full = self.cache[id],
                      let buffer = self.device.makeBuffer(bytes: indices, length: indices.count * MemoryLayout<UInt32>.stride) else { return }
                self.motionMeshes[id] = GPUMesh(vertices: full.vertices, indices: buffer, count: indices.count)
            }
        }
    }
    private var rodCache: [UUID: GPURods] = [:]
    private var objects: [SceneObject] = []
    private var selection: Set<UUID> = []
    private var reviewedObjects: Set<UUID> = []
    private var tool: TransformTool = .move
    var highlightedAxis: Int?
    /// While turning or resizing: where the drag started, so the gizmo holds still as the part settles on the plate.
    var dragPivot: SIMD3<Float>?
    /// Settings › the toolbar's axes switch: the gizmo follows the selected part's own axes rather than the plate's.
    var gizmoLocal = false
    /// The selection's shared orientation, nil when its parts are turned differently (the gizmo then follows the plate).
    private var localFrame: simd_float3x3?
    /// While dragging the gizmo: its axes when the drag began, so a turn in Local doesn't turn the handles under it.
    var dragFrame: simd_float3x3?
    /// The gizmo's axes as columns: the plate's, or the part's own in Local.
    var gizmoFrame: simd_float3x3 { dragFrame ?? (gizmoLocal ? localFrame : nil) ?? matrix_identity_float3x3 }
    private func gizmoAxis(_ axis: Int) -> SIMD3<Float> { gizmoFrame[axis] }
    /// Brush ring position and radius on the part being edited.
    var supportBrush: SIMD4<Float>?
    var supportBrushColor = SIMD3<Float>(0.18,0.62,0.30)
    var hoveredSupport: SupportEditing.PillarHit?
    private struct HoleCache { let transform: Transform, adjustments: PartAdjustments, shell: UUID?, cylinders: [HoleCylinder] }
    private var holeCylinders: [UUID:HoleCache] = [:]
    private var paintObject: UUID?, paintBuffer: MTLBuffer?, paintValues: [SIMD4<Float>] = []
    /// The newest stamps win if a part ever has more than the shader should loop over.
    private static let maximumPaintStamps = 2048
    func setSupportPaint(object: UUID?, stamps: [SIMD4<Float>]) {
        let values = Array(stamps.suffix(Self.maximumPaintStamps))
        paintObject = object
        guard values != paintValues else { return }
        paintValues = values
        paintBuffer = values.isEmpty ? nil : device.makeBuffer(bytes: values,length: values.count*MemoryLayout<SIMD4<Float>>.stride)
    }
    var activeConstraint: Int?
    private let overlay: MTLDepthStencilState
    private var lastCommand: UUID?
    private var plate: MTLBuffer
    private var plateSize = BuildPlate.size
    private let plateLabel: MTLTexture
    private weak var view: ViewportView?

    init(view: ViewportView) throws {
        guard let device = view.device, let queue = device.makeCommandQueue() else { throw ModelError.invalid("Metal is unavailable on this Mac.") }
        self.device = device; self.queue = queue; self.view = view
        plateLabel = try Self.makePlateLabel(device: device, queue: queue)
        let emptyDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm,width: 1,height: 1,mipmapped: false)
        guard let empty = device.makeTexture(descriptor: emptyDescriptor) else { throw ModelError.invalid("Could not allocate preview texture.") }
        let zero: [UInt8] = [0,0,0,0]
        zero.withUnsafeBytes { empty.replace(region: MTLRegionMake2D(0,0,1,1),mipmapLevel: 0,withBytes: $0.baseAddress!,bytesPerRow: 4) }
        emptySlice = empty
        view.colorPixelFormat = .bgra8Unorm_srgb; view.depthStencilPixelFormat = .depth32Float
        view.clearColor = MTLClearColor(red: 0,green: 0,blue: 0,alpha: 1)
        view.isPaused = true; view.enableSetNeedsDisplay = true
        guard let metalLayer = view.layer as? CAMetalLayer else { throw ModelError.invalid("Could not create the viewport presentation layer.") }
        // Present the model and native vector overlay in one compositor transaction.
        metalLayer.presentsWithTransaction = true
        let library = try device.makeLibrary(source: Self.shader, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "vertexMain")
        descriptor.fragmentFunction = library.makeFunction(name: "fragmentMain")
        descriptor.colorAttachments[0].pixelFormat = view.colorPixelFormat
        descriptor.colorAttachments[0].isBlendingEnabled = true
        descriptor.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
        descriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        descriptor.colorAttachments[0].sourceAlphaBlendFactor = .one
        descriptor.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
        descriptor.depthAttachmentPixelFormat = view.depthStencilPixelFormat
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        descriptor.fragmentFunction = library.makeFunction(name: "cutCapFragment")
        cutCapPipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        descriptor.vertexFunction = library.makeFunction(name: "vertexInstanced")
        descriptor.fragmentFunction = library.makeFunction(name: "fragmentMain")
        instancedPipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        descriptor.fragmentFunction = library.makeFunction(name: "cutCapFragment")
        instancedCutCapPipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        descriptor.vertexFunction = library.makeFunction(name: "dotVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "dotFragment")
        dotPipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        let mask = MTLRenderPipelineDescriptor()
        mask.vertexFunction = library.makeFunction(name: "vertexMain")
        mask.fragmentFunction = library.makeFunction(name: "selectionFragment")
        mask.colorAttachments[0].pixelFormat = .r8Unorm
        mask.depthAttachmentPixelFormat = view.depthStencilPixelFormat
        selectionPipeline = try device.makeRenderPipelineState(descriptor: mask)
        mask.vertexFunction = library.makeFunction(name: "vertexInstanced")
        instancedSelectionPipeline = try device.makeRenderPipelineState(descriptor: mask)
        mask.vertexFunction = library.makeFunction(name: "vertexMain")
        mask.fragmentFunction = library.makeFunction(name: "selectionCutFragment")
        selectionCutPipeline = try device.makeRenderPipelineState(descriptor: mask)
        guard let frustum = makeUnitFrustum(device: device) else { throw ModelError.invalid("Could not allocate support primitive.") }
        unitFrustum = frustum
        let outline = MTLRenderPipelineDescriptor()
        outline.vertexFunction = library.makeFunction(name: "outlineVertex")
        outline.fragmentFunction = library.makeFunction(name: "outlineFragment")
        outline.colorAttachments[0].pixelFormat = view.colorPixelFormat
        outline.depthAttachmentPixelFormat = view.depthStencilPixelFormat
        outlinePipeline = try device.makeRenderPipelineState(descriptor: outline)
        let background = MTLRenderPipelineDescriptor()
        background.vertexFunction = library.makeFunction(name: "outlineVertex")
        background.fragmentFunction = library.makeFunction(name: "backgroundFragment")
        background.colorAttachments[0].pixelFormat = view.colorPixelFormat
        background.depthAttachmentPixelFormat = view.depthStencilPixelFormat
        backgroundPipeline = try device.makeRenderPipelineState(descriptor: background)
        let cavity = MTLRenderPipelineDescriptor()
        cavity.vertexFunction = library.makeFunction(name:"outlineVertex")
        cavity.fragmentFunction = library.makeFunction(name:"cavityFragment")
        cavity.colorAttachments[0].pixelFormat = view.colorPixelFormat
        cavity.colorAttachments[0].isBlendingEnabled = true
        cavity.colorAttachments[0].sourceRGBBlendFactor = .one
        cavity.colorAttachments[0].destinationRGBBlendFactor = .sourceAlpha
        cavity.colorAttachments[0].sourceAlphaBlendFactor = .zero
        cavity.colorAttachments[0].destinationAlphaBlendFactor = .one
        cavityPipeline = try device.makeRenderPipelineState(descriptor:cavity)
        let aa = MTLRenderPipelineDescriptor()
        aa.vertexFunction = library.makeFunction(name:"outlineVertex")
        aa.fragmentFunction = library.makeFunction(name:"antialiasFragment")
        aa.colorAttachments[0].pixelFormat = view.colorPixelFormat
        antialiasPipeline = try device.makeRenderPipelineState(descriptor:aa)
        aa.fragmentFunction = library.makeFunction(name:"uvFragment")
        uvPipeline = try device.makeRenderPipelineState(descriptor:aa)
        aa.colorAttachments[0].pixelFormat = .rgba16Float
        aa.fragmentFunction = library.makeFunction(name:"bloomBrightFragment")
        bloomBrightPipeline = try device.makeRenderPipelineState(descriptor:aa)
        aa.fragmentFunction = library.makeFunction(name:"bloomBlurFragment")
        bloomBlurPipeline = try device.makeRenderPipelineState(descriptor:aa)
        let readDepth = MTLDepthStencilDescriptor()
        readDepth.depthCompareFunction = .lessEqual; readDepth.isDepthWriteEnabled = false
        guard let selectionDepth = device.makeDepthStencilState(descriptor: readDepth) else { throw ModelError.invalid("Could not create selection depth state.") }
        self.selectionDepth = selectionDepth
        let d = MTLDepthStencilDescriptor(); d.depthCompareFunction = .lessEqual; d.isDepthWriteEnabled = true
        guard let state = device.makeDepthStencilState(descriptor: d) else { throw ModelError.invalid("Could not create depth state.") }; depth = state
        let o = MTLDepthStencilDescriptor(); o.depthCompareFunction = .always; o.isDepthWriteEnabled = false
        guard let overlayState = device.makeDepthStencilState(descriptor: o) else { throw ModelError.invalid("Could not create overlay state.") }; overlay = overlayState
        guard let plateBuffer = Self.makePlate(device: device, size: plateSize) else { throw ModelError.invalid("Could not allocate plate.") }; plate = plateBuffer
        super.init()
        if let saved = view.workspace?.cameraState {
            lastCommand = view.workspace?.cameraStateCommand; camera = saved
        }
        if let orthographic = UserDefaults.standard.object(forKey: ViewportPreferences.orthographicKey) as? Bool { camera.orthographic = orthographic }
    }
    /// The plate sheet, then the FRONT label's quad just outside its front (−Y) edge.
    private static func makePlate(device: MTLDevice, size: SIMD3<Float>) -> MTLBuffer? {
        func vertex(_ x: Float, _ y: Float) -> Vertex { Vertex(position: SIMD3(x,y,-0.05)) }
        let x = size.x/2, y = size.y/2, l0 = -y-12, l1 = -y-4
        let p = [vertex(-x,-y),vertex(x,-y),vertex(x,y),vertex(-x,-y),vertex(x,y),vertex(-x,y),
                 vertex(-16,l0),vertex(16,l0),vertex(16,l1),vertex(-16,l0),vertex(16,l1),vertex(-16,l1)]
        return device.makeBuffer(bytes: p, length: p.count*MemoryLayout<Vertex>.stride)
    }
    /// Rasterize once for the separate label outside the front edge of the plate.
    private static func makePlateLabel(device: MTLDevice, queue: MTLCommandQueue) throws -> MTLTexture {
        let width = 512, height = 128
        var pixels = [UInt8](repeating: 0, count: width*height*4)
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width*4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            let text = NSAttributedString(string: "FRONT", attributes: [
                .font: NSFont.systemFont(ofSize: 90, weight: .semibold), .kern: 8, .foregroundColor: NSColor.white
            ])
            let line = CTLineCreateWithAttributedString(text)
            var ascent: CGFloat = 0, descent: CGFloat = 0
            let textWidth = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
            context.textPosition = CGPoint(x: (CGFloat(width)-textWidth)/2, y: (CGFloat(height)-ascent-descent)/2+descent)
            CTLineDraw(line, context)
            return true
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: true)
        guard drawn, let texture = device.makeTexture(descriptor: descriptor),
              let command = queue.makeCommandBuffer(), let blit = command.makeBlitCommandEncoder() else {
            throw ModelError.invalid("Could not create the build plate label.")
        }
        pixels.withUnsafeBytes { texture.replace(region: MTLRegionMake2D(0,0,width,height), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: width*4) }
        blit.generateMipmaps(for: texture); blit.endEncoding(); command.commit()
        return texture
    }
    /// Support preview geometry (plate space) and how far the plate is drawn below the parts while it shows.
    private var supports: [SupportPreviewCache.MeshInstance] = []
    /// Editing supports: how they show, and where each touches a part (for Dots).
    var supportView: SupportEditView = .seeThrough
    var supportDots: [SIMD3<Float>] = []
    private var plateDrop: Float = 0
    /// Z height of the visible build plate surface in scene space (drops by support lift when supports are shown).
    var plateZ: Float { -plateDrop }
    private(set) var clipHeight: Float?
    private var sectionImage: CGImage?
    private var sectionTexture: MTLTexture?
    private let emptySlice: MTLTexture
    private var detailImage: CGImage?
    private var detailTexture: MTLTexture?
    private var detailRect: CGRect?
    private var detailIsColor = false
    func setSlice(height: Float?, image: CGImage?, detail: CGImage? = nil, detailRect: CGRect? = nil) {
        clipHeight = height
        if sectionImage !== image {
            sectionImage = image
            sectionTexture = image.flatMap { try? MTKTextureLoader(device: device).newTexture(cgImage: $0,options: [.SRGB:false]) }
        }
        if detailImage !== detail {
            detailImage = detail
            detailTexture = detail.flatMap { try? MTKTextureLoader(device: device).newTexture(cgImage: $0,options: [.SRGB:false]) }
            // A grey image has no island tint; reading its single channel as red would paint everything red.
            detailIsColor = detail.map { $0.colorSpace?.model != .monochrome } ?? false
        }
        self.detailRect = detail == nil ? nil : detailRect
    }

    func update(objects: [SceneObject], selection: Set<UUID>, tool: TransformTool, command: CameraCommand,
                supports: [SupportPreviewCache.MeshInstance] = [], plateDrop: Float = 0, reviewedObjects: Set<UUID> = []) {
        let faces = objects.reduce(0) { $0 + $1.mesh.triangleCount }
        denseScene = supports.reduce(faces) { $0 + ($1.mesh?.triangleCount ?? 0) + $1.rods.count * (unitFrustum.count / 3) }
            >= MotionPreview.minimumTriangles
        if denseScene, zip(self.objects, objects).contains(where: { $0.id == $1.id && $0.transform != $1.transform }) {
            beginMotion()
        }
        self.objects = objects; self.selection = selection; self.reviewedObjects = reviewedObjects
        self.tool = tool; self.supports = supports; self.plateDrop = plateDrop
        localFrame = GizmoConstraint.localFrame(of: objects.filter { selection.contains($0.id) })
        // Finding how deep each hole goes tests every triangle, so it's only redone when something changes.
        var known: [UUID:HoleCache] = [:]
        for object in objects where object.adjustments.holes != nil {
            if let cached = holeCylinders[object.id], cached.transform == object.transform,
               cached.adjustments == object.adjustments, cached.shell == object.resolvedShell?.mesh?.id { known[object.id] = cached }
            else {
                known[object.id] = HoleCache(transform: object.transform,adjustments: object.adjustments,
                                             shell: object.resolvedShell?.mesh?.id,cylinders: object.holeCylinders())
            }
        }
        holeCylinders = known
        let meshes = objects.map(\.mesh) + objects.compactMap { $0.adjustments.hollow?.enabled == true ? $0.resolvedShell?.mesh : nil } + supports.compactMap(\.mesh)
        let ids = Set(meshes.map(\.id)); cache = cache.filter { ids.contains($0.key) }
        for mesh in meshes where cache[mesh.id] == nil {
            // Both shaders take just a float3 position. Copy it directly from
            // the import buffer, without constructing a second array on the UI thread.
            guard let vb = device.makeBuffer(bytes: mesh.positions, length: mesh.positions.count*MemoryLayout<SIMD3<Float>>.stride),
                  let ib = device.makeBuffer(bytes: mesh.indices, length: mesh.indices.count*MemoryLayout<UInt32>.stride) else {
                DispatchQueue.main.async { [weak view] in view?.workspace?.errorMessage = "Not enough GPU memory to display the mesh." }; continue
            }
            cache[mesh.id] = GPUMesh(vertices: vb,indices: ib,count: mesh.indices.count)
        }
        prepareMotionMeshes()
        let rodIDs = Set(supports.compactMap { $0.rods.isEmpty ? nil : $0.rodsID })
        rodCache = rodCache.filter { rodIDs.contains($0.key) }
        for support in supports where !support.rods.isEmpty && rodCache[support.rodsID] == nil {
            guard let buf = device.makeBuffer(bytes: support.rods, length: support.rods.count * MemoryLayout<SLASupports.Frustum>.stride) else { continue }
            rodCache[support.rodsID] = GPURods(buffer: buf, count: support.rods.count)
        }
        guard command.id != lastCommand else { return }; lastCommand = command.id
        switch command.action {
        case .home:
            // The home angle, centred on the plate and filling most of the view, whatever the printer and window.
            camera = Camera()
            let region = view?.interactionRect ?? NSRect(x:0,y:0,width:1,height:1), plate = BuildPlate.size
            let aspect = region.width > 1 && region.height > 1 ? Float(region.width/region.height) : 1.6
            camera.frame(Bounds(points: [SIMD3(-plate.x/2,-plate.y/2,0),SIMD3(plate.x/2,plate.y/2,0)]),
                         aspect:aspect,fill:0.78)
        case .frame(let bounds):
            let region = view?.interactionRect ?? NSRect(x:0,y:0,width:1,height:1)
            camera.frame(bounds,aspect:Float(region.width/max(region.height,1)))
        case .front: camera.yaw = 0; camera.pitch = 0
        case .right: camera.yaw = .pi/2; camera.pitch = 0
        case .top: camera.pitch = .pi/2-0.001
        case .toggleProjection: camera.orthographic.toggle()
        case .face(let face):
            camera.yaw = face.angles.x; camera.pitch = face.angles.y; camera.orthographic = true
        }
    }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    var accent = AppTheme.defaultAccent {
        didSet {
            if oldValue != accent { linearAccent = AppTheme.linearAccent(accent) }
        }
    }
    private var linearAccent = AppTheme.linearAccent(AppTheme.defaultAccent)

    func draw(in view: MTKView) {
        (view as? ViewportView)?.frameStarted()
        (view as? ViewportView)?.orientationCube.setAngles(yaw: camera.yaw, pitch: camera.pitch)
        RenderTrace.write("draw requested")
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let command = queue.makeCommandBuffer() else { RenderTrace.write("draw unavailable"); return }
        frameScene = nil
        if self.view?.workspace?.xrayEnabled != true {
            let width = drawable.texture.width, height = drawable.texture.height
            if shadedScene?.width != width || shadedScene?.height != height {
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:view.colorPixelFormat,width:width,height:height,mipmapped:false)
                d.storageMode = .private; d.usage = [.renderTarget,.shaderRead]
                shadedScene = device.makeTexture(descriptor:d)
            }
            if let shadedScene {
                pass.colorAttachments[0].texture = shadedScene
                frameScene = shadedScene
            }
        }
        RenderTrace.write("drawable acquired")
        command.addCompletedHandler { buffer in
            RenderTrace.write("GPU completed status=\(buffer.status.rawValue) error=\(String(describing:buffer.error))")
        }
        drawable.addPresentedHandler { _ in RenderTrace.write("drawable presented") }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        // Only parts under review get an outline; a selection shows by its colour.
        let showOutline = !reviewedObjects.isEmpty
        pass.depthAttachment.storeAction = .store
        guard let firstEncoder = command.makeRenderCommandEncoder(descriptor: pass) else { return }
        var encoder = firstEncoder
        encoder.setFragmentTexture(sectionTexture ?? emptySlice,index: 0)
        encoder.setFragmentTexture(plateLabel,index: 1)
        let vp = viewProjection(size: view.bounds.size)
        encoder.setRenderPipelineState(pipeline); encoder.setDepthStencilState(depth); encoder.setCullMode(.none); encoder.setFrontFacing(.counterClockwise)
        func uniforms(_ model: simd_float4x4 = matrix_identity_float4x4, _ color: SIMD4<Float>, mode: Float = 0, painted: Bool = false, holes: [HoleCylinder] = [], warm: Bool = false,
                      sliceArea: SIMD4<Float>? = nil, sliceColor: Bool = false, fresnel: Float = 0, lightLighting: Bool = false, rim: Float = 0, matte: Bool = false, shine: Float = 0) {
            var u = Uniforms(viewProjection: vp,model: model,color: color,options: SIMD4(mode,clipHeight == nil ? 0 : 1,clipHeight ?? 0,Float(view.drawableSize.height)))
            if let sliceArea { u.brush = sliceArea; u.paint.x = sliceColor ? 1 : 0 } // Cut face: where the sharp slice sits.
            u.plate.w = fresnel
            // The plate's FRONT edge mark (mode 2) and label (mode 4): neutral in Dark and Light (colour there means "selected"),
            // the theme's yellow in NERV.
            u.accent = mode == 2 || mode == 4 ? AppTheme.plateFrontLinear ?? linearAccent : linearAccent
            u.holes.y = warm ? 1 : 0 // NERV: warm lighting for parts and supports.
            if AppTheme.isUV && mode == 0 && rim == 0 { u.holes.y = 2 } // 405 nm: parts and supports glow at their edges.
            u.holes.z = rim // A selected part's rim (AppTheme.selectionRim), toward the colour in accent.
            if rim > 0 { u.accent = AppTheme.viewportPalette["selectionRim"] ?? SIMD4(color.x*0.35,color.y*0.35,color.z*0.35,1) }
            if !holes.isEmpty {
                // Each hole hides the part inside it, so it looks cut without changing the mesh.
                var values = holes.prefix(64).flatMap { [SIMD4($0.start,$0.radius),SIMD4($0.end,0)] }
                u.holes.x = Float(values.count/2)
                encoder.setFragmentBytes(&values,length: values.count*MemoryLayout<SIMD4<Float>>.stride,index: 3)
            }
            if painted {
                u.paint = SIMD4(supportBrushColor,Float(paintBuffer == nil ? 0 : paintValues.count))
                u.brush = supportBrush ?? .zero
                encoder.setFragmentBuffer(paintBuffer,offset: 0,index: 2)
            }
            if let workspace = self.view?.workspace {
                u.gridColor = workspace.viewportColor("grid")
                // Settings › Appearance: the plate grid's spacing (plate.z) and whether it shows at all (gridColor.w).
                if mode == 2 { u.plate.z = ViewportPreferences.gridSpacing; u.gridColor.w = ViewportPreferences.showGrid ? 1 : 0 }
                u.edgeColor = workspace.viewportColor("outline")
                u.backgroundTop = workspace.viewportColor("top")
            }
            if mode == 0 {
                u.gridColor = SIMD4(camera.right, StudioMaterial.specular)
                // The lighting uniforms use zero offsets for the original width and fill.
                u.edgeColor = SIMD4(camera.up, StudioMaterial.highlightWidth - 1)
                u.backgroundTop = SIMD4(camera.back, StudioMaterial.fillLight - 1)
                u.plate.z = AppTheme.viewportExposure
                if let shine = AppTheme.viewportShine { u.gridColor.w = shine }
                if let width = AppTheme.viewportHighlightWidth { u.edgeColor.w = width - 1 }
                if lightLighting {
                    let l = AppTheme.lightLighting
                    u.plate.z = l.exposure; u.gridColor.w = l.shine; u.edgeColor.w = l.width - 1
                }
                // Selected: a set white highlight (supports: none), so the selection colour stays clear.
                if matte { u.gridColor.w = shine }
            }
            encoder.setVertexBytes(&u,length: MemoryLayout<Uniforms>.stride,index: 1)
            encoder.setFragmentBytes(&u,length: MemoryLayout<Uniforms>.stride,index: 1)
        }
        // Screen-space background stays fixed while orbiting and never writes scene depth.
        encoder.setRenderPipelineState(backgroundPipeline); encoder.setDepthStencilState(overlay)
        let background = Float(AppTheme.viewportBackgroundLinear)
        uniforms(matrix_identity_float4x4,self.view?.workspace?.viewportColor("bottom") ?? SIMD4(background,background,background,1),mode: -1)
        encoder.drawPrimitives(type: .triangle,vertexStart: 0,vertexCount: 3)
        encoder.setRenderPipelineState(pipeline); encoder.setDepthStencilState(depth)
        // With supports shown, the plate is drawn lower so the parts sit on their pillars as they will print.
        var lowered = matrix_identity_float4x4; lowered.columns.3.z = -plateDrop
        let plateOpacity=camera.plateOpacity(at:-plateDrop-0.05)
        func drawPlate(opacity:Float) {
            if plateSize != BuildPlate.size, let rebuilt = Self.makePlate(device: device, size: BuildPlate.size) { plate = rebuilt; plateSize = BuildPlate.size }
            encoder.setRenderPipelineState(pipeline)
            encoder.setDepthStencilState(opacity<1 ? selectionDepth:depth)
            encoder.setFragmentTexture(plateLabel,index:1)
            let plateGray=AppTheme.plateBackgroundLinear
            var color=self.view?.workspace?.viewportColor("plate") ?? SIMD4(plateGray,plateGray,plateGray,1)
            color.w=opacity
            uniforms(lowered,color,mode:2)
            encoder.setVertexBuffer(plate,offset:0,index:0);encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:6)
            var labelColor = accent; labelColor.w = opacity
            uniforms(lowered,labelColor,mode:4)
            encoder.drawPrimitives(type:.triangle,vertexStart:6,vertexCount:6)
        }
        // Opaque from above. From below, draw after the model with read-only
        // depth so the translucent sheet cannot hide the geometry behind it.
        if plateOpacity==1 { drawPlate(opacity:1) }
        // The printer's build volume (Viewport › Show Build Volume): a post up from each plate corner and the outline at
        // its height, as thin lines the parts hide.
        if ViewportPreferences.showBuildVolume {
            let size = BuildPlate.size, x = size.x/2, y = size.y/2, z0 = -plateDrop, z1 = z0 + size.z
            let corners = [SIMD2(-x,-y), SIMD2(x,-y), SIMD2(x,y), SIMD2(-x,y)]
            var points: [Vertex] = []
            func line(_ a: SIMD3<Float>, _ b: SIMD3<Float>) { points += [Vertex(position: a), Vertex(position: b)] }
            for (i, c) in corners.enumerated() {
                let n = corners[(i + 1) % 4]
                line(SIMD3(c.x, c.y, z0), SIMD3(c.x, c.y, z1))
                line(SIMD3(c.x, c.y, z1), SIMD3(n.x, n.y, z1))
            }
            if let buffer = device.makeBuffer(bytes: points, length: points.count * MemoryLayout<Vertex>.stride) {
                uniforms(matrix_identity_float4x4, self.view?.workspace?.viewportColor("outline") ?? SIMD4(0.3, 0.3, 0.3, 1), mode: 1)
                encoder.setVertexBuffer(buffer, offset: 0, index: 0)
                encoder.drawPrimitives(type: .line, vertexStart: 0, vertexCount: points.count)
            }
        }
        if let workspace = self.view?.workspace, workspace.xrayEnabled {
            encoder.endEncoding()
            do {
                if xray == nil { xray = try XRayGPU(device:device,format:view.colorPixelFormat) }
                let draws: [XRayGPU.Draw] = objects.compactMap { object in
                    guard let mesh = cache[object.mesh.id] else { return nil }
                    // Parts: crisp surfaces plus a little thickness fill, whether or not the mesh is closed.
                    return .init(vertices:mesh.vertices,indices:mesh.indices,count:mesh.count,
                                 model:object.transform.matrix,density:Float(workspace.xrayObjectDensity[object.id] ?? 1),
                                 surface:Float(workspace.xrayPartSurface),fill:Float(workspace.xrayPartFill))
                }
                var supportDraws: [XRayGPU.Draw] = []
                for support in supports {
                    let model = support.placement.matrix
                    if let m = support.mesh, let mesh = cache[m.id] {
                        supportDraws.append(.init(vertices:mesh.vertices,indices:mesh.indices,count:mesh.count,model:model,density:1,surface:0,fill:1))
                    }
                    if let rods = rodCache[support.rodsID], rods.count > 0 {
                        supportDraws.append(.init(vertices:unitFrustum.vertices,indices:unitFrustum.indices,count:unitFrustum.count,model:model,density:1,surface:0,fill:1,rods:rods.buffer,instanceCount:rods.count))
                    }
                }
                // Supports first, so the part is laid over them. Drawn after, their haze covered the whole part.
                if !supportDraws.isEmpty {
                    try xray?.encode(command:command,pass:pass,size:view.drawableSize,vp:vp,
                                     draws:supportDraws,density:Float(workspace.xrayDensity),exposure:Float(workspace.xrayExposure),
                                     contrast:Float(workspace.xrayContrast),invert:workspace.xrayInvert,
                                     blur:workspace.xrayBlur,grain:workspace.xrayGrain,clip:clipHeight,
                                     preserveScene:true,opacity:0.5,ink:XRayInk.supports)
                }
                try xray?.encode(command:command,pass:pass,size:view.drawableSize,vp:viewProjection(size:view.bounds.size),
                                 draws:draws,density:Float(workspace.xrayDensity),exposure:Float(workspace.xrayExposure),
                                 contrast:Float(workspace.xrayContrast),invert:workspace.xrayInvert,
                                 blur:workspace.xrayBlur,grain:workspace.xrayGrain,clip:clipHeight,preserveScene:true,ink:XRayInk.part)
                encodeXRaySlice(command:command,pass:pass,vp:vp)
                if plateOpacity<1 {
                    pass.colorAttachments[0].loadAction = .load;pass.depthAttachment.loadAction = .load
                    if let e=command.makeRenderCommandEncoder(descriptor:pass) {
                        encoder=e;drawPlate(opacity:plateOpacity);e.endEncoding()
                    }
                }
                if !reviewedObjects.isEmpty, let e = encodeReviewOutline(command: command, pass: pass, vp: vp, view: view) {
                    e.endEncoding()
                }
                present(command,drawable:drawable,in:view); return
            } catch {
                workspace.xrayEnabled = false; workspace.errorMessage = "X-Ray: \(error.localizedDescription)"
                present(command,drawable:drawable,in:view); return
            }
        }
        let objectColor = AppTheme.viewportPalette["part"] ?? SIMD4<Float>(0.38,0.38,0.38,1)
        // A selected part is a step lighter all over, so it stands out even when its outline is hidden or the plate is busy.
        let selectedColor = AppTheme.selectedPartLinear ?? SIMD4<Float>(0.9,0.9,0.9,1)
        let warmLight = AppTheme.isNerv
        // Only the shaded navigation pass may use reduced indices. Tool hits,
        // X-ray, cut faces, editing, close-ups and every settled frame stay exact.
        let moving = denseScene && motionEnd != nil && clipHeight == nil && !tool.editsPart && !showOutline
        for object in objects {
            guard var mesh = cache[object.mesh.id] else { continue }
            if moving, let preview = motionMeshes[object.mesh.id] {
                let m = object.transform.matrix
                let stretch = max(simd_length(m.columns.0), simd_length(m.columns.1), simd_length(m.columns.2))
                let worldCell = simd_reduce_max(object.mesh.bounds.size) * stretch / Float(MotionPreview.cells)
                if worldCell <= 2 * worldPerPoint(at: object.ownCenter, height: view.bounds.height) {
                    mesh = preview
                }
            }
            var physical = object; physical.transform.position.z += plateDrop
            let offPlate = !BuildPlate.contains(physical.worldBounds)
            let color: SIMD4<Float> = offPlate ? SIMD4(0.85,0.05,0.04,1) : selection.contains(object.id) ? selectedColor : objectColor
            let holes = holeCylinders[object.id]?.cylinders ?? []
            // NERV's warm light would turn a selection's colour orange; selected parts keep theirs.
            let selected = !offPlate && selection.contains(object.id)
            uniforms(object.transform.matrix,color,painted: object.id == paintObject,holes: holes,warm: warmLight && !offPlate && !selected,
                     rim: selected ? AppTheme.selectionRim : 0, matte: selected, shine: AppTheme.selectionShine)
            encoder.setVertexBuffer(mesh.vertices,offset: 0,index: 0)
            encoder.drawIndexedPrimitives(type: .triangle,indexCount: mesh.count,indexType: .uint32,indexBuffer: mesh.indices,indexBufferOffset: 0)
            // The cavity is only seen through a hole or an opening.
            if object.adjustments.hollow?.enabled == true, let shell = object.resolvedShell?.mesh, let inner = cache[shell.id] {
                uniforms(object.transform.matrix,SIMD4(color.x*0.7,color.y*0.7,color.z*0.7,1),holes: holes)
                encoder.setVertexBuffer(inner.vertices,offset: 0,index: 0)
                encoder.drawIndexedPrimitives(type: .triangle,indexCount: inner.count,indexType: .uint32,indexBuffer: inner.indices,indexBufferOffset: 0)
            }
            // The hole's own wall.
            if !holes.isEmpty {
                var wall: [Vertex] = []
                for cylinder in holes {
                    let axis = simd_normalize(cylinder.end-cylinder.start)
                    let side = simd_normalize(simd_cross(axis,abs(axis.z) < 0.9 ? SIMD3(0,0,1) : SIMD3(1,0,0))), other = simd_cross(axis,side)
                    for k in 0..<24 {
                        func rim(_ i: Int,_ end: SIMD3<Float>) -> Vertex {
                            let angle = Float(i)/24*2 * .pi, out = side*cos(angle)+other*sin(angle)
                            return Vertex(position: end+out*cylinder.radius)
                        }
                        wall += [rim(k,cylinder.start),rim(k+1,cylinder.start),rim(k+1,cylinder.opening),rim(k,cylinder.start),rim(k+1,cylinder.opening),rim(k,cylinder.opening)]
                    }
                }
                if let buffer = device.makeBuffer(bytes: wall,length: wall.count*MemoryLayout<Vertex>.stride) {
                    uniforms(matrix_identity_float4x4,SIMD4(color.x*0.55,color.y*0.55,color.z*0.55,1))
                    encoder.setVertexBuffer(buffer,offset: 0,index: 0)
                    encoder.drawPrimitives(type: .triangle,vertexStart: 0,vertexCount: wall.count)
                }
            }
        }
        func drawSupports(color: SIMD4<Float>, selectedColor: SIMD4<Float>? = nil) {
            for supports in supports {
                let held = selectedColor != nil && !supports.objectIDs.isDisjoint(with: selection)
                // Selected: no grazing lift or highlight, which would grey the selection colour.
                uniforms(supports.placement.matrix,held ? selectedColor! : color,warm: warmLight && !held,fresnel: held ? 0 : supportFresnel,
                         lightLighting: held && AppTheme.selectedSupportsLitLikeLight, matte: held)
                if let m = supports.mesh, let mesh = cache[m.id] {
                    encoder.setRenderPipelineState(pipeline)
                    encoder.setVertexBuffer(mesh.vertices,offset: 0,index: 0)
                    encoder.drawIndexedPrimitives(type: .triangle,indexCount: mesh.count,indexType: .uint32,indexBuffer: mesh.indices,indexBufferOffset: 0)
                }
                if let rods = rodCache[supports.rodsID], rods.count > 0 {
                    encoder.setRenderPipelineState(instancedPipeline)
                    encoder.setVertexBuffer(unitFrustum.vertices,offset: 0,index: 0)
                    encoder.setVertexBuffer(rods.buffer,offset: 0,index: 4)
                    encoder.drawIndexedPrimitives(type: .triangle,indexCount: unitFrustum.count,indexType: .uint32,indexBuffer: unitFrustum.indices,indexBufferOffset: 0,instanceCount: rods.count)
                    encoder.setRenderPipelineState(pipeline)
                }
            }
        }
        // While editing supports, they're drawn later as a see-through layer (or as dots) so the part's surface stays in
        // view, unless Solid is chosen.
        let ghostSupports = tool.editsPart && supportView != .solid
        // Supports: a dark grey (sRGB #3D3D3D), darker than the part so they read as their own material.
        let supportColor = AppTheme.linearAccent(SIMD4(0x3D,0x3D,0x3D,0xFF) / 255)
        // A selected part's supports take on a light tint of the selection: they move, copy and delete with it.
        if !ghostSupports { drawSupports(color: supportColor, selectedColor: AppTheme.viewportPalette["selectedSupports"]) }
        func drawLiveCaps(height: Float) {
            encoder.setRenderPipelineState(cutCapPipeline); encoder.setCullMode(.front)
            var draws: [(GPUMesh, simd_float4x4)] = objects.compactMap { o in cache[o.mesh.id].map { ($0, o.transform.matrix) } }
            if !ghostSupports { draws += supports.compactMap { s in s.mesh.flatMap { cache[$0.id] }.map { ($0, s.placement.matrix) } } }
            for (mesh, model) in draws {
                var u = Uniforms(viewProjection: vp, model: model, color: sliceFaceColor, options: SIMD4(0, 1, height, 0))
                encoder.setVertexBytes(&u,length: MemoryLayout<Uniforms>.stride,index: 1)
                encoder.setFragmentBytes(&u,length: MemoryLayout<Uniforms>.stride,index: 1)
                encoder.setVertexBuffer(mesh.vertices,offset: 0,index: 0)
                encoder.drawIndexedPrimitives(type: .triangle,indexCount: mesh.count,indexType: .uint32,indexBuffer: mesh.indices,indexBufferOffset: 0)
            }
            if !ghostSupports {
                encoder.setRenderPipelineState(instancedCutCapPipeline)
                for s in supports {
                    guard let rods = rodCache[s.rodsID], rods.count > 0 else { continue }
                    var u = Uniforms(viewProjection: vp, model: s.placement.matrix, color: sliceFaceColor, options: SIMD4(0, 1, height, 0))
                    encoder.setVertexBytes(&u,length: MemoryLayout<Uniforms>.stride,index: 1)
                    encoder.setFragmentBytes(&u,length: MemoryLayout<Uniforms>.stride,index: 1)
                    encoder.setVertexBuffer(unitFrustum.vertices,offset: 0,index: 0)
                    encoder.setVertexBuffer(rods.buffer,offset: 0,index: 4)
                    encoder.drawIndexedPrimitives(type: .triangle,indexCount: unitFrustum.count,indexType: .uint32,indexBuffer: unitFrustum.indices,indexBufferOffset: 0,instanceCount: rods.count)
                }
            }
            encoder.setRenderPipelineState(pipeline); encoder.setCullMode(.none)
        }
        if liveCut, let height = clipHeight { drawLiveCaps(height: height) }
        // The support a click would delete, slightly proud of the real one so it reads as a highlight. With dots showing
        // it's the dot that lights up instead (see `drawSupportDots`).
        if let hovered = hoveredSupport, !(tool.editsPart && supportView.showsDots) {
            let sides = 16, radius = hovered.radius+0.04
            var vertices: [Vertex] = []
            func tube(_ a: SIMD3<Float>, _ b: SIMD3<Float>) {
                guard simd_distance(a,b) > 1e-3 else { return } // A joined tip has no shaft of its own.
                let axis = simd_normalize(b-a)
                let side = simd_normalize(simd_cross(axis,abs(axis.z) < 0.9 ? SIMD3(0,0,1) : SIMD3(1,0,0))), other = simd_cross(axis,side)
                for k in 0..<sides {
                    func rim(_ i: Int,_ end: SIMD3<Float>) -> Vertex {
                        let angle = Float(i)/Float(sides)*2 * .pi, out = side*cos(angle)+other*sin(angle)
                        return Vertex(position: end+out*radius)
                    }
                    vertices += [rim(k,a),rim(k+1,a),rim(k+1,b),rim(k,a),rim(k+1,b),rim(k,b)]
                }
            }
            tube(hovered.displayBottom,hovered.displayTop)
            if let knee = hovered.displayKnee, let contact = hovered.displayContact { tube(knee,contact) }
            if let buffer = device.makeBuffer(bytes: vertices,length: vertices.count*MemoryLayout<Vertex>.stride) {
                uniforms(matrix_identity_float4x4,SIMD4(0.85,0.18,0.16,1),mode: 1)
                encoder.setVertexBuffer(buffer,offset: 0,index: 0)
                encoder.drawPrimitives(type: .triangle,vertexStart: 0,vertexCount: vertices.count)
            }
        }
        if let height = clipHeight, sectionTexture != nil {
            func quad(_ x0: Float, _ y0: Float, _ x1: Float, _ y1: Float, z: Float) -> MTLBuffer? {
                let points: [SIMD3<Float>] = [SIMD3(x0,y0,z),SIMD3(x1,y0,z),SIMD3(x1,y1,z),SIMD3(x0,y0,z),SIMD3(x1,y1,z),SIMD3(x0,y1,z)]
                let vertices = points.map { Vertex(position: $0) }
                return device.makeBuffer(bytes: vertices,length: vertices.count*MemoryLayout<Vertex>.stride)
            }
            let x: Float = BuildPlate.size.x/2, y: Float = BuildPlate.size.y/2
            let area = detailTexture == nil ? nil : detailRect.map {
                SIMD4(Float($0.minX),Float($0.minY),Float($0.width),Float($0.height)) }
            if let buffer = quad(-x,-y,x,y,z: height+0.002) {
                // The cut face in the selection outline's colour, converted for the view like the outline (it used the raw
                // accent, which showed lighter and, in Dark, still the old orange).
                uniforms(matrix_identity_float4x4,sliceFaceColor,mode: 3,sliceArea: area)
                encoder.setVertexBuffer(buffer,offset: 0,index: 0)
                encoder.drawPrimitives(type: .triangle,vertexStart: 0,vertexCount: 6)
            }
            // The sharp slice over the part of the plate in view; the coarse face leaves that area to it.
            if let area, let detailTexture,
               let buffer = quad((area.x-0.5)*2*x,(area.y-0.5)*2*y,(area.x+area.z-0.5)*2*x,(area.y+area.w-0.5)*2*y,z: height+0.003) {
                encoder.setFragmentTexture(detailTexture,index: 0)
                uniforms(matrix_identity_float4x4,sliceFaceColor,mode: 5,sliceArea: area,sliceColor: detailIsColor)
                encoder.setVertexBuffer(buffer,offset: 0,index: 0)
                encoder.drawPrimitives(type: .triangle,vertexStart: 0,vertexCount: 6)
                encoder.setFragmentTexture(sectionTexture ?? emptySlice,index: 0)
            }
        }
        // The contact contour needs a second geometry pass over the whole
        // plate. Restore it with the full mesh as soon as motion settles.
        if !moving {
            encoder.endEncoding()
            encodeCavity(command:command,pass:pass,vp:vp,view:view)
            pass.colorAttachments[0].loadAction = .load
            pass.depthAttachment.loadAction = .load
            guard let afterCavity = command.makeRenderCommandEncoder(descriptor:pass) else { return }
            encoder = afterCavity
        }
        /// A dot where each support touches the part, the same size at any zoom: dim where the part hides it, full
        /// where it faces you. Dark with a light rim, so it reads on any part colour.
        func drawSupportDots() {
            guard !supportDots.isEmpty else { return }
            var points = supportDots.map { SIMD4($0, 1) }
            guard let buffer = device.makeBuffer(bytes: &points, length: points.count * MemoryLayout<SIMD4<Float>>.stride) else { return }
            encoder.setRenderPipelineState(dotPipeline); encoder.setCullMode(.none)
            encoder.setVertexBuffer(buffer, offset: 0, index: 0)
            let radius = 4 * Float(view.window?.backingScaleFactor ?? 2)
            let fill = AppTheme.linearAccent(SIMD4(0x3D,0x3D,0x3D,0xFF) / 255), rim = AppTheme.linearAccent(SIMD4(0xE6,0xE6,0xE6,0xFF) / 255)
            for (state, alpha) in [(overlay, Float(0.35)), (selectionDepth, Float(1))] {
                var u = Uniforms(viewProjection: vp, model: matrix_identity_float4x4, color: SIMD4(fill.x, fill.y, fill.z, alpha),
                                 options: SIMD4(radius, Float(view.drawableSize.width), Float(view.drawableSize.height), 0))
                u.accent = SIMD4(rim.x, rim.y, rim.z, 1)
                encoder.setDepthStencilState(state)
                encoder.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
                encoder.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: points.count)
            }
            // The dot a click would delete: red and a little larger, drawn over everything.
            if let hovered = hoveredSupport, let shown = hovered.displayContact {
                var one = [SIMD4(shown, 1)]
                guard let dot = device.makeBuffer(bytes: &one, length: MemoryLayout<SIMD4<Float>>.stride) else { return }
                encoder.setVertexBuffer(dot, offset: 0, index: 0)
                let red = AppTheme.linearAccent(SIMD4(0.85,0.18,0.16,1)), light = AppTheme.linearAccent(SIMD4(1,0.75,0.72,1))
                var u = Uniforms(viewProjection: vp, model: matrix_identity_float4x4, color: SIMD4(red.x, red.y, red.z, 1),
                                 options: SIMD4(radius*1.4, Float(view.drawableSize.width), Float(view.drawableSize.height), 0))
                u.accent = SIMD4(light.x, light.y, light.z, 1)
                encoder.setDepthStencilState(overlay)
                encoder.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
                encoder.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: 1)
            }
        }
        if ghostSupports && supportView != .dots {
            encoder.setRenderPipelineState(pipeline); encoder.setDepthStencilState(selectionDepth)
            encoder.setCullMode(.none); encoder.setFrontFacing(.counterClockwise)
            drawSupports(color: SIMD4(objectColor.x,objectColor.y,objectColor.z,0.22))
        }
        if ghostSupports && supportView.showsDots { drawSupportDots() }
        if plateOpacity<1 { drawPlate(opacity:plateOpacity) }
        if showOutline {
            encoder.endEncoding()
            guard let resumed = encodeReviewOutline(command: command, pass: pass, vp: vp, view: view) else {
                present(command,drawable: drawable,in: view); return
            }
            encoder = resumed
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentTexture(sectionTexture ?? emptySlice,index: 0)
            encoder.setFragmentTexture(plateLabel,index: 1)
        }
        encoder.endEncoding()
        present(command,drawable: drawable,in: view)
    }

    /// A depth-tested model mask keeps screen-space cavity shading off the plate/UI.
    private func encodeCavity(command:MTLCommandBuffer,pass:MTLRenderPassDescriptor,vp:simd_float4x4,view:MTKView) {
        guard let sceneDepth = pass.depthAttachment.texture else { return }
        let w = sceneDepth.width, h = sceneDepth.height
        if selectionTexture?.width != w || selectionTexture?.height != h {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.r8Unorm,width:w,height:h,mipmapped:false)
            d.usage = [.renderTarget,.shaderRead]; d.storageMode = .private
            selectionTexture = device.makeTexture(descriptor:d)
        }
        guard let mask = selectionTexture else { return }
        let m = MTLRenderPassDescriptor()
        m.colorAttachments[0].texture = mask; m.colorAttachments[0].loadAction = .clear; m.colorAttachments[0].storeAction = .store
        m.depthAttachment.texture = sceneDepth; m.depthAttachment.loadAction = .load; m.depthAttachment.storeAction = .store
        guard let e = command.makeRenderCommandEncoder(descriptor:m) else { return }
        e.setRenderPipelineState(selectionPipeline); e.setDepthStencilState(selectionDepth); e.setCullMode(.none)
        var draws = objects.compactMap { o -> (GPUMesh,simd_float4x4)? in cache[o.mesh.id].map { ($0,o.transform.matrix) } }
        for support in supports {
            if let m = support.mesh, let mesh = cache[m.id] {
                draws.append((mesh,support.placement.matrix))
            }
        }
        for (mesh,model) in draws {
            var u = Uniforms(viewProjection:vp,model:model,color:.zero,options:SIMD4(0,clipHeight == nil ? 0:1,clipHeight ?? 0,0))
            e.setVertexBytes(&u,length:MemoryLayout<Uniforms>.stride,index:1)
            e.setFragmentBytes(&u,length:MemoryLayout<Uniforms>.stride,index:1)
            e.setVertexBuffer(mesh.vertices,offset:0,index:0)
            e.drawIndexedPrimitives(type:.triangle,indexCount:mesh.count,indexType:.uint32,indexBuffer:mesh.indices,indexBufferOffset:0)
        }
        e.setRenderPipelineState(instancedSelectionPipeline)
        for support in supports {
            guard let rods = rodCache[support.rodsID], rods.count > 0 else { continue }
            var u = Uniforms(viewProjection:vp,model:support.placement.matrix,color:.zero,options:SIMD4(0,clipHeight == nil ? 0:1,clipHeight ?? 0,0))
            e.setVertexBytes(&u,length:MemoryLayout<Uniforms>.stride,index:1)
            e.setFragmentBytes(&u,length:MemoryLayout<Uniforms>.stride,index:1)
            e.setVertexBuffer(unitFrustum.vertices,offset:0,index:0)
            e.setVertexBuffer(rods.buffer,offset:0,index:4)
            e.drawIndexedPrimitives(type:.triangle,indexCount:unitFrustum.count,indexType:.uint32,indexBuffer:unitFrustum.indices,indexBufferOffset:0,instanceCount:rods.count)
        }
        e.endEncoding()
        // Depth is sampled here, so do not attach it simultaneously for rendering.
        let out = MTLRenderPassDescriptor()
        out.colorAttachments[0].texture = pass.colorAttachments[0].texture
        out.colorAttachments[0].loadAction = .load; out.colorAttachments[0].storeAction = .store
        // Pipeline retains matching depth format, with a separate unused depth target omitted below.
        guard let c = command.makeRenderCommandEncoder(descriptor:out) else { return }
        c.setRenderPipelineState(cavityPipeline)
        var u = Uniforms(viewProjection:vp,model:vp.inverse,
                         color:SIMD4(StudioMaterial.cavityDarkness,StudioMaterial.edgeHighlight,StudioMaterial.contactLine,StudioMaterial.lineWidth),
                         options:SIMD4(Float(w),Float(h),StudioMaterial.cavityRadius,Float(view.drawableSize.width/max(view.bounds.width,1))))
        c.setFragmentBytes(&u,length:MemoryLayout<Uniforms>.stride,index:1)
        c.setFragmentTexture(sceneDepth,index:0); c.setFragmentTexture(mask,index:1)
        c.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3); c.endEncoding()
    }

    /// The current section stays legible over the radiograph without hiding its density detail.
    private func encodeXRaySlice(command:MTLCommandBuffer,pass:MTLRenderPassDescriptor,vp:simd_float4x4) {
        guard let height = clipHeight, let sectionTexture else { return }
        let x = BuildPlate.size.x/2, y = BuildPlate.size.y/2, z = height+0.002
        let points:[SIMD3<Float>] = [[-x,-y,z],[x,-y,z],[x,y,z],[-x,-y,z],[x,y,z],[-x,y,z]]
        let vertices = points.map { Vertex(position:$0) }
        guard let buffer = device.makeBuffer(bytes:vertices,length:vertices.count*MemoryLayout<Vertex>.stride) else { return }
        let layer = MTLRenderPassDescriptor()
        layer.colorAttachments[0].texture = pass.colorAttachments[0].texture
        layer.colorAttachments[0].loadAction = .load; layer.colorAttachments[0].storeAction = .store
        layer.depthAttachment.texture = pass.depthAttachment.texture
        layer.depthAttachment.loadAction = .clear; layer.depthAttachment.storeAction = .dontCare
        guard let e = command.makeRenderCommandEncoder(descriptor:layer) else { return }
        // The X-ray cut face, in each mode's own colour (a deeper cyan in Dark and Light, yellow-green in NERV), half see-through.
        var color = AppTheme.viewportPalette["xrayCut"] ?? accent; color.w = 0.5
        var u = Uniforms(viewProjection:vp,model:matrix_identity_float4x4,color:color,options:SIMD4(3,0,0,0))
        e.setRenderPipelineState(pipeline); e.setDepthStencilState(overlay); e.setCullMode(.none)
        e.setVertexBytes(&u,length:MemoryLayout<Uniforms>.stride,index:1)
        e.setFragmentBytes(&u,length:MemoryLayout<Uniforms>.stride,index:1)
        e.setFragmentTexture(sectionTexture,index:0); e.setFragmentTexture(plateLabel,index:1)
        e.setVertexBuffer(buffer,offset:0,index:0)
        e.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:6); e.endEncoding()
    }

    /// 405 nm's bloom: the scene's bright parts at half size, blurred across then down. Returns the blurred texture.
    private func encodeBloom(command: MTLCommandBuffer, scene: MTLTexture) -> MTLTexture? {
        let width = max(scene.width/2,1), height = max(scene.height/2,1)
        if bloomTextures.first?.width != width || bloomTextures.first?.height != height {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba16Float,width:width,height:height,mipmapped:false)
            d.storageMode = .private; d.usage = [.renderTarget,.shaderRead]
            bloomTextures = (0..<2).compactMap { _ in device.makeTexture(descriptor:d) }
        }
        guard bloomTextures.count == 2 else { return nil }
        func pass(_ pipeline: MTLRenderPipelineState, from source: MTLTexture, to target: MTLTexture, direction: SIMD2<Float>) -> Bool {
            let p = MTLRenderPassDescriptor()
            p.colorAttachments[0].texture = target; p.colorAttachments[0].loadAction = .dontCare; p.colorAttachments[0].storeAction = .store
            guard let e = command.makeRenderCommandEncoder(descriptor:p) else { return false }
            var direction = direction
            e.setRenderPipelineState(pipeline); e.setFragmentTexture(source,index:0)
            e.setFragmentBytes(&direction,length:MemoryLayout<SIMD2<Float>>.stride,index:0)
            e.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3); e.endEncoding()
            return true
        }
        guard pass(bloomBrightPipeline,from:scene,to:bloomTextures[0],direction:.zero),
              pass(bloomBlurPipeline,from:bloomTextures[0],to:bloomTextures[1],direction:SIMD2(1,0)),
              pass(bloomBlurPipeline,from:bloomTextures[1],to:bloomTextures[0],direction:SIMD2(0,1)) else { return nil }
        return bloomTextures[0]
    }

    /// Native path rasterization and the Metal drawable must become visible together.
    /// Waiting for scheduling (not GPU completion) is required by transactional presentation.
    private func present(_ command: MTLCommandBuffer,drawable: CAMetalDrawable,in view: MTKView) {
        if let scene = frameScene {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = drawable.texture
            pass.colorAttachments[0].loadAction = .dontCare; pass.colorAttachments[0].storeAction = .store
            let bloom = AppTheme.isUV ? encodeBloom(command:command,scene:scene) : nil
            if !AppTheme.isUV { bloomTextures = [] }
            let finish = bloom == nil ? antialiasPipeline : uvPipeline
            if let e = command.makeRenderCommandEncoder(descriptor:pass) {
                e.setRenderPipelineState(finish); e.setFragmentTexture(scene,index:0)
                e.setFragmentTexture(bloom,index:1)
                e.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3); e.endEncoding()
            }
        }
        if let viewport = self.view {
            viewport.transformOverlay.drawings = gizmoDrawings(size: view.bounds.size)
            viewport.transformOverlay.displayIfNeeded()
            let size = view.bounds.size
            viewport.issueOverlay.place { [unowned self] point in self.screen(point, size: size) }
            viewport.issueOverlay.displayIfNeeded()
            viewport.orientationCube.displayIfNeeded()
        }
        command.commit()
        command.waitUntilScheduled()
        drawable.present()
    }

    /// Outline only the visible selection silhouette, at constant screen width. Reuse one R8 mask;
    /// scene depth prevents outlining hidden parts or drawing triangulation edges across the model.
    private func encodeReviewOutline(command: MTLCommandBuffer, pass: MTLRenderPassDescriptor,
                                        vp: simd_float4x4, view: MTKView) -> MTLRenderCommandEncoder? {
        let width = Int(view.drawableSize.width), height = Int(view.drawableSize.height)
        // Only parts under review are outlined, in orange.
        let outlined = reviewedObjects, color = SIMD4<Float>(1, 0.603827, 0, 1)
        if selectionTexture?.width != width || selectionTexture?.height != height {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: max(1,width), height: max(1,height), mipmapped: false)
            descriptor.usage = [.renderTarget,.shaderRead]; descriptor.storageMode = .private
            selectionTexture = device.makeTexture(descriptor: descriptor)
        }
        var maskReady = false
        if let texture = selectionTexture, let sceneDepth = pass.depthAttachment.texture {
            let mask = MTLRenderPassDescriptor()
            mask.colorAttachments[0].texture = texture
            mask.colorAttachments[0].loadAction = .clear; mask.colorAttachments[0].storeAction = .store
            mask.depthAttachment.texture = sceneDepth
            // Ghost surfaces do not write scene depth; start the review mask with defined depth.
            mask.depthAttachment.loadAction = self.view?.workspace?.xrayEnabled == true ? .clear : .load
            mask.depthAttachment.clearDepth = 1; mask.depthAttachment.storeAction = .store
            if let encoder = command.makeRenderCommandEncoder(descriptor: mask) {
                encoder.setDepthStencilState(selectionDepth); encoder.setFrontFacing(.counterClockwise)
                var inverseVP = vp.inverse
                encoder.setFragmentBytes(&inverseVP,length: MemoryLayout<simd_float4x4>.stride,index: 2)
                encoder.setFragmentTexture(sectionTexture ?? emptySlice,index: 0)
                // Uncut: every face as drawn. Cut: the outside as drawn, then the inside seen through the cut as its cut face.
                let passes: [(MTLRenderPipelineState, MTLCullMode)] = clipHeight == nil ? [(selectionPipeline, .none)]
                    : [(selectionPipeline, .back), (selectionCutPipeline, .front)]
                for (state, cull) in passes {
                    encoder.setRenderPipelineState(state); encoder.setCullMode(cull)
                    for object in objects where outlined.contains(object.id) {
                        guard let mesh = cache[object.mesh.id] else { continue }
                        var u = Uniforms(viewProjection: vp, model: object.transform.matrix, color: color, options: SIMD4(0, clipHeight == nil ? 0 : 1, clipHeight ?? 0, 0))
                        encoder.setVertexBytes(&u,length: MemoryLayout<Uniforms>.stride,index: 1)
                        encoder.setFragmentBytes(&u,length: MemoryLayout<Uniforms>.stride,index: 1)
                        encoder.setVertexBuffer(mesh.vertices,offset: 0,index: 0)
                        encoder.drawIndexedPrimitives(type: .triangle,indexCount: mesh.count,indexType: .uint32,indexBuffer: mesh.indices,indexBufferOffset: 0)
                    }
                }
                encoder.endEncoding(); maskReady = true
            }
        }
        pass.colorAttachments[0].loadAction = .load
        pass.depthAttachment.loadAction = .load
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        if maskReady, let texture = selectionTexture {
            encoder.setRenderPipelineState(outlinePipeline); encoder.setDepthStencilState(overlay)
            encoder.setCullMode(.none)
            let radius = Float(1.5*view.drawableSize.width/max(view.bounds.width,1))
            var u = Uniforms(viewProjection: vp, model: matrix_identity_float4x4, color: color, options: SIMD4(0,0,0,radius))
            u.accent = color
            encoder.setFragmentBytes(&u,length: MemoryLayout<Uniforms>.stride,index: 1)
            encoder.setFragmentTexture(texture,index: 0)
            encoder.drawPrimitives(type: .triangle,vertexStart: 0,vertexCount: 3)
        }
        return encoder
    }

    func viewProjection(size: CGSize) -> simd_float4x4 {
        let region = view?.interactionRect ?? NSRect(origin: .zero,size: size)
        let projection = camera.matrix(aspect: Float(region.width/max(region.height,1)))
        return ViewportProjection.extending(projection,canvas: SIMD2(Float(size.width),Float(size.height)),
                                            contentOrigin: SIMD2(Float(region.minX),Float(region.minY)),
                                            contentSize: SIMD2(Float(region.width),Float(region.height)))
    }
    func ray(point: NSPoint, size: CGSize) -> (SIMD3<Float>, SIMD3<Float>) {
        let inverse = viewProjection(size: size).inverse
        let x = Float(point.x/max(size.width,1))*2-1, y = Float(point.y/max(size.height,1))*2-1
        let a = inverse*SIMD4(x,y,0,1), b = inverse*SIMD4(x,y,1,1)
        let p = SIMD3(a.x,a.y,a.z)/a.w, q = SIMD3(b.x,b.y,b.z)/b.w
        return (p,simd_normalize(q-p))
    }
    // MARK: Transform gizmo

    /// The parts' own centre (see `SceneObject.pivot`), so it stays on the same spot of the part as it turns; held where
    /// a turn or resize started until it ends.
    var gizmoPivot: SIMD3<Float>? {
        guard tool.isTransform else { return nil }
        return dragPivot ?? SceneObject.pivot(of: objects.filter { selection.contains($0.id) })
    }
    func toCamera(from point: SIMD3<Float>) -> SIMD3<Float> { camera.orthographic ? camera.back : simd_normalize(camera.eye - point) }
    func screen(_ point: SIMD3<Float>, size: CGSize) -> SIMD2<Float>? {
        let c = viewProjection(size: size)*SIMD4(point,1)
        guard c.w > 1e-5 else { return nil }
        return SIMD2((c.x/c.w+1)*0.5*Float(size.width), (c.y/c.w+1)*0.5*Float(size.height))
    }
    /// World-space length of one view point at the pivot, so handles keep a constant screen size.
    func worldPerPoint(at point: SIMD3<Float>, height: CGFloat) -> Float {
        let h = Float(max(view?.interactionRect.height ?? height,1))
        if camera.orthographic { return 2*camera.distance*0.45/h }
        return 2*max(simd_dot(point-camera.eye, -camera.back),0.01)*tan(45 * .pi/360)/h
    }
    /// When a rotation plane is edge-on, ray/plane intersection is singular. Project the
    /// visible semicircle instead and choose its closest segment; never jump to its rear half.
    func edgeOnRotationVector(point: NSPoint,pivot: SIMD3<Float>,axis: Int,size: CGSize) -> SIMD3<Float>? {
        let u = gizmoAxis((axis+1)%3), v = gizmoAxis((axis+2)%3)
        let radius = Self.ringRadius*worldPerPoint(at: pivot,height: size.height)
        let p = SIMD2(Float(point.x),Float(point.y)), back = toCamera(from: pivot)
        var best: Float = .infinity, vector: SIMD3<Float>?
        for i in 0..<192 {
            let a = Float(i)/192*2 * .pi, b = Float(i+1)/192*2 * .pi
            let va = (u*cos(a)+v*sin(a))*radius, vb = (u*cos(b)+v*sin(b))*radius
            guard simd_dot((va+vb)*0.5,back) >= 0,
                  let sa = screen(pivot+va,size: size), let sb = screen(pivot+vb,size: size) else { continue }
            let ab = sb-sa, t = simd_clamp(simd_dot(p-sa,ab)/max(simd_length_squared(ab),1e-6),0,1)
            let distance = simd_distance_squared(p,sa+ab*t)
            if distance < best { best = distance; vector = va+(vb-va)*t }
        }
        return vector
    }
    /// The rotate gizmo's ring for an axis (nil: the outer ring that turns in the view), in world units at `pivot`.
    func rotationRingRadius(axis: Int?, at pivot: SIMD3<Float>, size: CGSize) -> Float {
        (axis == nil ? Self.outerRingRadius : Self.ringRadius)*worldPerPoint(at: pivot,height: size.height)
    }
    private static let handleLength: Float = 95, ringRadius: Float = 80, outerRingRadius: Float = 94
    private static let scaleCenterRingRadius: Float = 24
    // Preserve the existing scale-axis/plane proportions independently of its compact center ring.
    private static let scaleHandleRatio = outerRingRadius/110
    private struct HandleShape {
        var path: [SIMD3<Float>] = []
        var face: [SIMD3<Float>] = []
    }
    /// Geometry is shared by rendering and picking; handles remain fixed in view points.
    private func gizmoShapes(size: CGSize) -> (unit: Float, shapes: [HandleShape])? {
        guard let pivot = gizmoPivot else { return nil }
        let unit = worldPerPoint(at: pivot,height: size.height)
        let innerUnit = unit*(tool == .scale ? Self.scaleHandleRatio : 1)
        let back = toCamera(from: pivot)
        var shapes = Array(repeating: HandleShape(),count: 7)
        func ring(_ u: SIMD3<Float>, _ v: SIMD3<Float>, radius: Float) -> [SIMD3<Float>] {
            (0...96).map { i in let a = Float(i)/96*2 * .pi; return pivot+(u*cos(a)+v*sin(a))*radius*unit }
        }
        for axis in 0..<3 {
            let u = gizmoAxis((axis+1)%3), v = gizmoAxis((axis+2)%3)
            if tool == .rotate {
                // Only the front semicircle is interactive, as in Blender. Break hidden segments.
                let full = ring(u,v,radius: Self.ringRadius)
                shapes[axis].path = full
            } else {
                if abs(simd_dot(gizmoAxis(axis),back)) < 0.98 {
                    shapes[axis].path = [pivot+gizmoAxis(axis)*12*innerUnit,pivot+gizmoAxis(axis)*Self.handleLength*innerUnit]
                }
                // Plane handles exclude their color axis: red=YZ, green=ZX, blue=XY.
                if abs(simd_dot(gizmoAxis(axis),back)) > 0.12 {
                    let corners: [SIMD3<Float>] = [pivot+(u*27+v*27)*innerUnit,pivot+(u*42+v*27)*innerUnit,
                                                 pivot+(u*42+v*42)*innerUnit,pivot+(u*27+v*42)*innerUnit]
                    shapes[axis+3] = HandleShape(path: corners+[corners[0]],face: corners)
                }
            }
        }
        shapes[6].path = ring(camera.right,camera.up,radius: tool == .move ? 10 : (tool == .scale ? Self.scaleCenterRingRadius : Self.outerRingRadius))
        return (unit,shapes)
    }
    private func visibleSegment(_ a: SIMD3<Float>, _ b: SIMD3<Float>, handle: Int, unit: Float) -> Bool {
        guard tool == .rotate, handle < 3, let pivot = gizmoPivot else { return true }
        return simd_dot((a+b)*0.5-pivot,toCamera(from: pivot)) >= -unit*0.5
    }
    func hitGizmo(point: NSPoint, size: CGSize) -> Int? {
        guard let gizmo = gizmoShapes(size: size) else { return nil }
        let p = SIMD2(Float(point.x),Float(point.y))
        var best: (axis: Int,distance: Float)?
        for (handle,shape) in gizmo.shapes.enumerated() {
            if tool != .rotate, handle < 3, let tip = shape.path.last,
               let pTip = screen(tip+gizmoAxis(handle)*(tool == .move ? 7*gizmo.unit : 0),size: size) {
                let distance = simd_distance(p,pTip)
                if distance < 10, distance < best?.distance ?? .infinity { best = (handle,distance) }
            }
            let face = shape.face.compactMap { screen($0,size: size) }
            if face.count == 4 {
                let signs = (0..<4).map { i -> Float in
                    let a = face[i], b = face[(i+1)%4]
                    return (b.x-a.x)*(p.y-a.y)-(b.y-a.y)*(p.x-a.x)
                }
                if signs.allSatisfy({ $0 >= 0 }) || signs.allSatisfy({ $0 <= 0 }) { return handle }
            }
            for (a,b) in zip(shape.path,shape.path.dropFirst()) where visibleSegment(a,b,handle: handle,unit: gizmo.unit) {
                guard let sa = screen(a,size: size), let sb = screen(b,size: size) else { continue }
                let ab = sb-sa, t = simd_clamp(simd_dot(p-sa,ab)/max(simd_length_squared(ab),1e-6),0,1)
                let distance = simd_distance(p,sa+ab*t)
                if distance < (handle >= 3 && handle < 6 ? 4 : 8), distance < best?.distance ?? .infinity {
                    best = (handle,distance)
                }
            }
        }
        return best?.axis
    }
    /// Project the same world-space handle shapes used for picking into native vector paths.
    /// AppKit supplies joined corners and coverage antialiasing at the window's backing scale.
    private func gizmoDrawings(size: CGSize) -> [GizmoDrawing] {
        guard let gizmo = gizmoShapes(size: size) else { return [] }
        func project(_ points: [SIMD3<Float>]) -> [NSPoint]? {
            let result = points.compactMap { screen($0,size: size) }.map { NSPoint(x: CGFloat($0.x),y: CGFloat($0.y)) }
            return result.count == points.count ? result : nil
        }
        var drawings: [GizmoDrawing] = []
        if let activeConstraint, activeConstraint < 6, let pivot = gizmoPivot {
            let axes = activeConstraint < 3 ? [activeConstraint] : (0..<3).filter { $0 != activeConstraint-3 }
            let matrix = viewProjection(size:size), p = matrix*SIMD4(pivot,1)
            let rect = (view?.interactionRect ?? NSRect(origin:.zero,size:size)).insetBy(dx:1,dy:1)
            if p.w > 1e-5 {
                let origin = NSPoint(x:CGFloat((p.x/p.w+1)*0.5)*size.width,
                                     y:CGFloat((p.y/p.w+1)*0.5)*size.height)
                for axis in axes {
                    let d = matrix*SIMD4(gizmoAxis(axis),0)
                    // Homogeneous derivative stays correct for perspective and orthographic views.
                    let direction = NSPoint(x:CGFloat(d.x*p.w-p.x*d.w)*size.width,
                                            y:CGFloat(d.y*p.w-p.y*d.w)*size.height)
                    if let points = GizmoDrawing.axisLine(origin:origin,direction:direction,rect:rect) {
                        drawings.append(GizmoDrawing(points:points,closed:false,
                                                     color:ViewportAxisPalette.colors[axis].withAlphaComponent(0.60),lineWidth:1))
                    }
                }
            }
        }
        for (handle,shape) in gizmo.shapes.enumerated() {
            let base = handle == 6 ? NSColor(calibratedWhite: AppTheme.isLight ? 0.25 : 0.85,alpha: 1) : ViewportAxisPalette.colors[handle%3]
            let color = handle == highlightedAxis ? (base.blended(withFraction:0.35,of:.white) ?? base) :
                        base.withAlphaComponent(activeConstraint == nil ? 1 : 0.45)
            let width: CGFloat = handle == highlightedAxis ? 3.6 : 2.2
            if shape.face.count == 4, let face = project(shape.face) {
                drawings.append(GizmoDrawing(points: face,closed: true,color: color,lineWidth: 0,fill: color))
            } else {
                var run: [SIMD3<Float>] = []
                func appendRun() {
                    guard run.count > 1, let points = project(run) else { run = []; return }
                    let closed = run.first == run.last
                    drawings.append(GizmoDrawing(points: closed ? Array(points.dropLast()) : points,
                                                 closed: closed,color: color,lineWidth: width))
                    run = []
                }
                for (a,b) in zip(shape.path,shape.path.dropFirst()) {
                    if visibleSegment(a,b,handle: handle,unit: gizmo.unit) {
                        if run.isEmpty { run.append(a) }; run.append(b)
                    } else { appendRun() }
                }
                appendRun()
            }
            guard tool != .rotate, handle < 3, let tip = shape.path.last else { continue }
            let direction = gizmoAxis(handle)
            if tool == .scale {
                let tipUnit = gizmo.unit*Self.scaleHandleRatio
                let u = gizmoAxis((handle+1)%3)*4*tipUnit, v = gizmoAxis((handle+2)%3)*4*tipUnit
                let w = direction*4*tipUnit
                let corners = [tip-u-v-w,tip+u-v-w,tip+u+v-w,tip-u+v-w,
                               tip-u-v+w,tip+u-v+w,tip+u+v+w,tip-u+v+w]
                if let points = project(corners) {
                    // Fill the box silhouette once: no internal triangle edges or alpha seams.
                    drawings.append(GizmoDrawing(points: GizmoDrawing.convexHull(points),closed: true,color: color,lineWidth: 0,fill: color))
                }
            } else {
                let side = simd_cross(direction,toCamera(from: tip))
                if simd_length_squared(side) > 1e-8 {
                    let edge = simd_normalize(side)*5*gizmo.unit
                    if let points = project([tip-edge,tip+edge,tip+direction*14*gizmo.unit]) {
                        drawings.append(GizmoDrawing(points: points,closed: true,color: color,lineWidth: 0,fill: color))
                    }
                }
            }
        }
        return drawings
    }

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Vertex { float3 position; };
    struct Uniforms { float4x4 vp; float4x4 model; float4 color; float4 options; float4 accent; float4 gridColor; float4 edgeColor; float4 backgroundTop; float4 paint; float4 brush; float4 holes; float4 plate; };
    struct Out { float4 position [[position]]; float3 worldPosition; float2 plateXY; float worldZ; };
    struct OutlineOut { float4 position [[position]]; };
    vertex OutlineOut outlineVertex(uint id [[vertex_id]]) {
        float2 p = float2((id << 1) & 2, id & 2);
        return { float4(p*2.0-1.0,0,1) };
    }
    fragment float selectionFragment(Out in [[stage_in]],constant Uniforms &u [[buffer(1)]]) {
        if(u.options.y>0.5 && in.worldZ>u.options.z-0.001) discard_fragment();
        return 1.0;
    }
    // While cut: looking into the open part (a back face) means seeing its cut face, which is drawn separately at the
    // cut height. Such pixels count as the part at the cut face's depth, so the outline goes round the cut face too
    // instead of fighting it pixel by pixel along the far edge.
    struct MaskOut { float mask [[color(0)]]; float depth [[depth(any)]]; };
    // While a part moves in the cut view: the cut face drawn from the part itself. The part's inside (its back faces)
    // only shows where you look in through the cut, so drawing those in the cut face's colour, at their own depth,
    // fills exactly the cut face and follows the part until the plate has been sliced again.
    fragment float4 cutCapFragment(Out in [[stage_in]],constant Uniforms &u [[buffer(1)]]) {
        if (in.worldZ > u.options.z-0.001) discard_fragment();
        return float4(u.color.rgb,1);
    }
    // Back faces only; the outside of the part goes through selectionFragment with its own depth untouched.
    fragment MaskOut selectionCutFragment(Out in [[stage_in]],constant Uniforms &u [[buffer(1)]],constant float4x4 &inverseVP [[buffer(2)]],
                                          texture2d<float> section [[texture(0)]]) {
        if (in.worldZ > u.options.z-0.001) discard_fragment();
        float4 c = u.vp*float4(in.worldPosition,1);
        float4 a = inverseVP*float4(c.xy/c.w,0,1), b = inverseVP[2];
        float denominator = b.z-u.options.z*b.w;
        if (abs(denominator) < 1e-12) discard_fragment();
        float depth = (u.options.z*a.w-a.z)/denominator;
        float4 w = a+depth*b;
        constexpr sampler s(coord::normalized,address::clamp_to_zero,filter::nearest);
        if (section.sample(s,(w.xy/w.w)/u.plate.xy+0.5).a < 0.01) discard_fragment(); // Not over the cut face.
        return { 1.0, saturate(depth-1e-5) };
    }
    float3 cavityPosition(float2 pixel,float depth,constant Uniforms &u) {
        float2 ndc=float2(pixel.x/u.options.x*2-1,1-pixel.y/u.options.y*2);
        float4 p=u.model*float4(ndc,depth,1);
        return p.xyz/p.w;
    }
    fragment float4 cavityFragment(OutlineOut in [[stage_in]],constant Uniforms &u [[buffer(1)]],
                                   depth2d<float> depth [[texture(0)]],texture2d<float> mask [[texture(1)]]) {
        uint2 pixel=uint2(in.position.xy);
        float z=depth.read(pixel);
        float3 p=cavityPosition(in.position.xy,z,u);
        float3 n=normalize(cross(dfdx(p),dfdy(p)));
        float3 eye=cavityPosition(in.position.xy,0,u);
        n*=dot(n,eye-p)<0 ? -1.0:1.0;
        if(mask.read(pixel).r<0.5 || z>=1) return float4(0,0,0,1);
        float scale=max(length(dfdx(p)),length(dfdy(p)));
        float dark=0,bright=0,contactEdge=0;
        const float2 dirs[]={float2(1,0),float2(-1,0),float2(0,1),float2(0,-1),
                             float2(.707,.707),float2(-.707,.707),float2(.707,-.707),float2(-.707,-.707)};
        // Keep cavity shading local to edges. Wide discrete rings produced
        // artificial contour bands across otherwise flat recess floors.
        const float radii[]={1.0,2.0,3.5,5.0};
        const float weights[]={0.65,0.85,0.6,0.3};
        if(u.options.z>0 && (u.color.x>0 || u.color.y>0))
        for(int r=0;r<4;r++) for(int i=0;i<8;i++) {
            float radius=radii[r]*u.options.w*u.options.z;
            float2 qPixel=in.position.xy+dirs[i]*radius;
            if(any(qPixel<0) || qPixel.x>=u.options.x || qPixel.y>=u.options.y) continue;
            uint2 q=uint2(qPixel);
            if(mask.read(q).r<0.5) continue;
            float3 delta=cavityPosition(float2(q)+0.5,depth.read(q),u)-p;
            float distance=length(delta);
            if(distance<1e-6 || distance>scale*radius*3) continue;
            float curvature=dot(n,delta)/distance;
            dark+=weights[r]*smoothstep(0.035,0.45,curvature);
            bright+=weights[r]*smoothstep(0.035,0.45,-curvature);
        }
        // Independent narrow contact contour: keep overlap rims legible with
        // both concave cavity and convex-edge brightening switched off.
        if(u.color.z>0 && u.color.w>0) for(int i=0;i<8;i++) {
            float2 qPixel=in.position.xy+dirs[i]*u.color.w*u.options.w;
            if(any(qPixel<0) || qPixel.x>=u.options.x || qPixel.y>=u.options.y) continue;
            uint2 q=uint2(qPixel);
            if(mask.read(q).r<0.5 || depth.read(q)>=1) continue;
            float3 delta=cavityPosition(float2(q)+0.5,depth.read(q),u)-p;
            contactEdge=max(contactEdge,smoothstep(0.2,1.0,dot(n,delta)/max(scale,1e-6)));
        }
        float factor=clamp((1-u.color.x*dark/12+u.color.y*bright/12)*(1-u.color.z*contactEdge),0.48,1.16);
        // UNorm render targets clamp values above one before blending. Encode
        // darkening in alpha and a restrained additive lift for convex ridges.
        return float4(float3(max(factor-1,0.0)*0.35),min(factor,1.0));
    }
    // FXAA-style smoothing of the scene at one pixel.
    static float3 antialiased(texture2d<float> scene, float2 pixel) {
        constexpr sampler s(coord::normalized,address::clamp_to_edge,filter::linear);
        float2 texel=1.0/float2(scene.get_width(),scene.get_height());
        float2 uv=pixel*texel;
        float3 m=scene.sample(s,uv).rgb;
        float3 nw=scene.sample(s,uv+float2(-1,-1)*texel).rgb;
        float3 ne=scene.sample(s,uv+float2(1,-1)*texel).rgb;
        float3 sw=scene.sample(s,uv+float2(-1,1)*texel).rgb;
        float3 se=scene.sample(s,uv+float2(1,1)*texel).rgb;
        const float3 luma=float3(0.299,0.587,0.114);
        float lm=dot(m,luma),lnw=dot(nw,luma),lne=dot(ne,luma),lsw=dot(sw,luma),lse=dot(se,luma);
        float low=min(lm,min(min(lnw,lne),min(lsw,lse)));
        float high=max(lm,max(max(lnw,lne),max(lsw,lse)));
        if(high-low<max(0.015,high*0.12)) return m;
        float2 dir=float2(-((lnw+lne)-(lsw+lse)),(lnw+lsw)-(lne+lse));
        float reduce=max((lnw+lne+lsw+lse)*0.03125,0.0078125);
        dir=clamp(dir/(min(abs(dir.x),abs(dir.y))+reduce),float2(-6),float2(6))*texel;
        float3 a=0.5*(scene.sample(s,uv+dir*(-1.0/6)).rgb+scene.sample(s,uv+dir*(1.0/6)).rgb);
        float3 b=a*0.5+0.25*(scene.sample(s,uv-dir*0.5).rgb+scene.sample(s,uv+dir*0.5).rgb);
        float lb=dot(b,luma);
        return lb<low || lb>high ? a:b;
    }
    fragment float4 antialiasFragment(OutlineOut in [[stage_in]],texture2d<float> scene [[texture(0)]]) {
        return float4(antialiased(scene,in.position.xy),1);
    }
    // 405 nm's bloom, first step: the scene's light above a threshold, at half size (four scene pixels averaged).
    fragment float4 bloomBrightFragment(OutlineOut in [[stage_in]],texture2d<float> scene [[texture(0)]]) {
        constexpr sampler s(coord::normalized,address::clamp_to_edge,filter::linear);
        float2 uv = in.position.xy*2.0/float2(scene.get_width(),scene.get_height());
        return float4(max(scene.sample(s,uv).rgb-0.22,0.0),1);
    }
    // Then a Gaussian blur (sigma 4 half-size pixels, about 8 on screen) along one direction; run across, then down.
    fragment float4 bloomBlurFragment(OutlineOut in [[stage_in]],texture2d<float> source [[texture(0)]],constant float2 &direction [[buffer(0)]]) {
        constexpr sampler s(coord::pixel,address::clamp_to_edge,filter::linear);
        float3 sum = float3(0); float total = 0;
        for (int i = -12; i <= 12; i++) {
            float w = exp(-float(i*i)/32.0);
            sum += source.sample(s,in.position.xy+direction*float(i)).rgb*w; total += w;
        }
        return float4(sum/total,1);
    }
    // 405 nm: the antialiased scene plus the blurred bloom, tinted violet.
    fragment float4 uvFragment(OutlineOut in [[stage_in]],texture2d<float> scene [[texture(0)]],texture2d<float> bloom [[texture(1)]]) {
        constexpr sampler s(coord::normalized,address::clamp_to_edge,filter::linear);
        float2 p = in.position.xy;
        float3 glow = bloom.sample(s,p/float2(scene.get_width(),scene.get_height())).rgb;
        return float4(antialiased(scene,p)+glow*float3(0.75,0.55,1.0)*2.0,1);
    }
    fragment float4 backgroundFragment(OutlineOut in [[stage_in]], constant Uniforms &u [[buffer(1)]]) {
        // Metal pixel Y starts at the top of the drawable.
        float t = clamp(in.position.y/max(u.options.w,1.0),0.0,1.0);
        float3 grey = mix(u.backgroundTop.rgb,u.color.rgb,t);
        // Dither in display space at one 8-bit level, then decode for the sRGB render target.
        // Pixel-locked interleaved noise breaks up bands without animation or colored speckles.
        float3 encoded = select(1.055*pow(grey,float3(1.0/2.4))-0.055,grey*12.92,grey<=0.0031308);
        float noise = fract(52.9829189*fract(dot(floor(in.position.xy),float2(0.06711056,0.00583715))))-0.5;
        encoded = clamp(encoded+noise/255.0,0.0,1.0);
        grey = select(pow((encoded+0.055)/1.055,float3(2.4)),encoded/12.92,encoded<=0.04045);
        return float4(grey,1);
    }
    fragment float4 outlineFragment(OutlineOut in [[stage_in]], constant Uniforms &u [[buffer(1)]], texture2d<float> mask [[texture(0)]]) {
        constexpr sampler s(coord::pixel,address::clamp_to_zero,filter::nearest);
        float2 p = in.position.xy;
        if (mask.sample(s,p).r > 0.5) discard_fragment();
        const float2 directions[] = {float2(1,0),float2(-1,0),float2(0,1),float2(0,-1),
            float2(0.7071,0.7071),float2(-0.7071,0.7071),float2(0.7071,-0.7071),float2(-0.7071,-0.7071)};
        for (int r=1; r<=int(ceil(u.options.w)); ++r) {
            for (int i=0; i<8; ++i) {
                if (mask.sample(s,p+directions[i]*min(float(r),u.options.w)).r > 0.5) return float4(u.accent.rgb,1);
            }
        }
        discard_fragment();
        return float4(0);
    }
    // Support contact dots: a square around each point, sized in pixels (options.x radius, options.yz drawable size),
    // nudged toward the eye so a dot on a surface passes the depth test against it.
    struct DotOut { float4 position [[position]]; float2 corner; };
    vertex DotOut dotVertex(uint id [[vertex_id]], uint instance [[instance_id]], const device float4 *dots [[buffer(0)]], constant Uniforms &u [[buffer(1)]]) {
        const float2 corners[6] = {float2(-1,-1),float2(1,-1),float2(1,1),float2(-1,-1),float2(1,1),float2(-1,1)};
        float2 c = corners[id];
        float4 p = u.vp * float4(dots[instance].xyz,1);
        p.xy += c * u.options.x * 2.0 / max(u.options.yz,float2(1)) * p.w;
        p.z -= 0.0005 * p.w;
        DotOut o; o.position = p; o.corner = c; return o;
    }
    fragment float4 dotFragment(DotOut in [[stage_in]], constant Uniforms &u [[buffer(1)]]) {
        float r = length(in.corner), edge = max(fwidth(r), 0.001);
        float alpha = 1.0 - smoothstep(1.0 - edge, 1.0, r);
        if (alpha <= 0.0) discard_fragment();
        float rim = smoothstep(0.62 - edge, 0.62 + edge, r);
        return float4(mix(u.color.rgb, u.accent.rgb, rim), alpha * u.color.a);
    }
    struct Frustum { float4 low; float4 high; };
    vertex Out vertexInstanced(uint id [[vertex_id]], uint inst [[instance_id]],
                               const device float3 *unit [[buffer(0)]],
                               constant Uniforms &u [[buffer(1)]],
                               const device Frustum *rods [[buffer(4)]]) {
        Frustum f = rods[inst];
        float3 a = f.low.xyz, b = f.high.xyz;
        float3 delta = b - a;
        float len = length(delta);
        float3 axis = len > 1e-6 ? delta / len : float3(0, 0, 1);
        float3 ref = abs(axis.z) < 0.9 ? float3(0, 0, 1) : float3(1, 0, 0);
        float3 side = normalize(cross(axis, ref));
        float3 up = cross(axis, side);
        float3 v = unit[id];
        float r = mix(f.low.w, f.high.w, v.z);
        float3 local = a + axis * (v.z * len) + (side * v.x + up * v.y) * r;
        float4 world = u.model * float4(local, 1);
        Out o; o.position = u.vp * world;
        o.worldPosition = world.xyz;
        o.plateXY = local.xy; o.worldZ = world.z; return o;
    }
    vertex Out vertexMain(uint id [[vertex_id]], const device Vertex *v [[buffer(0)]], constant Uniforms &u [[buffer(1)]]) {
        float4 world = u.model * float4(v[id].position,1);
        Out o; o.position = u.vp * world;
        o.worldPosition = world.xyz;
        o.plateXY = v[id].position.xy; o.worldZ = world.z; return o;
    }
    fragment float4 fragmentMain(Out in [[stage_in]], constant Uniforms &u [[buffer(1)]], bool front [[front_facing]], texture2d<float> section [[texture(0)]], texture2d<float> plateLabel [[texture(1)]], constant float4 *stamps [[buffer(2)]], constant float4 *holes [[buffer(3)]]) {
        // Geometric face normal in world space: source normals cannot smooth print geometry.
        // Evaluate derivatives before divergent/discard branches; Metal pixel Y points down.
        float3 faceNormal = cross(dfdy(in.worldPosition),dfdx(in.worldPosition));
        // A face lying on the cut (a part starting at the next layer) belongs above it.
        if (u.options.x < 0.5 && u.options.y > 0.5 && in.worldZ > u.options.z-0.001) discard_fragment();
        if (u.options.x > 4.5) {
            // The sharp slice for part of the plate (u.brush: x, y, width, height as plate fractions).
            constexpr sampler s(coord::normalized,address::clamp_to_edge,filter::linear);
            float4 pixel = section.sample(s,(in.plateXY/u.plate.xy+0.5-u.brush.xy)/u.brush.zw);
            if (max(pixel.r,max(pixel.g,pixel.b)) < 0.5) discard_fragment();
            return (u.paint.x > 0.5 && pixel.r > pixel.g*1.5) ? float4(0.114,0.0116,0.0194,u.color.a) : u.color;
        }
        if (u.options.x > 3.5) {
            constexpr sampler s(coord::normalized,address::clamp_to_zero,filter::linear,mip_filter::linear);
            float2 uv = (in.plateXY-float2(-16,-u.plate.y*0.5-12))/float2(32,8);
            // Bitmap rows run opposite the plate's +Y direction.
            float alpha = plateLabel.sample(s,float2(uv.x,1.0-uv.y)).a;
            if (alpha < 0.01) discard_fragment();
            return float4(u.accent.rgb,alpha*u.color.a);
        }
        if (u.options.x > 2.5) {
            constexpr sampler s(coord::normalized,address::clamp_to_edge,filter::nearest);
            float2 f = in.plateXY/u.plate.xy+0.5;
            if (u.brush.z > 0 && all(f >= u.brush.xy) && all(f <= u.brush.xy+u.brush.zw)) discard_fragment(); // Sharp slice here.
            float4 pixel = section.sample(s,f);
            if (pixel.a < 0.01) discard_fragment();
            return pixel.r > pixel.g*1.5 ? float4(0.114,0.0116,0.0194,u.color.a) : u.color;
        }
        if (u.options.x > 1.5) {
            // Grid and plate share one fragment/depth value: no competing line primitives.
            float2 cell = in.plateXY / (u.plate.z > 0 ? u.plate.z : 10.0);
            float2 footprint = max(fwidth(cell),float2(0.000001));
            float2 distanceToLine = abs(fract(cell + 0.5) - 0.5) / footprint;
            float2 coverage = 1.0 - smoothstep(float2(0.35),float2(1.35),distanceToLine);
            // Fade each axis separately when cells become smaller than a few pixels.
            coverage *= 1.0 - smoothstep(float2(0.12),float2(0.5),footprint);
            float grid = max(coverage.x,coverage.y)*u.gridColor.w;
            float2 edgePixels = (u.plate.xy*0.5-abs(in.plateXY)) / max(fwidth(in.plateXY),float2(0.000001));
            float edge = 1.0 - smoothstep(0.5,1.5,min(edgePixels.x,edgePixels.y));
            // Neutral matte plate under a broad, soft environment light. A small
            // diffuse lift adds surface depth without a sharp/glossy reflection.
            float2 lightOffset = (in.plateXY-float2(-45.0,25.0))/float2(145.0,100.0);
            float diffuse = 0.003 * exp(-dot(lightOffset,lightOffset)*1.5);
            float3 plateColor = u.color.rgb+diffuse;
            float3 color = mix(plateColor,u.gridColor.rgb,grid);
            color = mix(color,u.edgeColor.rgb,edge);
            // Front is -Y, consistent with the camera cube's Front view.
            // About 2 px wide: at 1 px it vanished on Light's pale plate at a grazing angle.
            float frontEdge = (1.0-smoothstep(18.0,20.0,abs(in.plateXY.x))) *
                (1.0-smoothstep(1.5,2.5,(in.plateXY.y+u.plate.y*0.5)/max(fwidth(in.plateXY.y),0.000001)));
            return float4(mix(color,u.accent.rgb,frontEdge),u.color.a);
        }
        if (u.options.x > 0.5) return u.color;
        for (int i = 0; i < int(u.holes.x); i++) {
            float3 a = holes[i*2].xyz, b = holes[i*2+1].xyz, axis = normalize(b-a), offset = in.worldPosition-a;
            float along = dot(offset,axis), length = distance(a,b);
            if (along > -0.5 && along < length && dot(offset,offset)-along*along < holes[i*2].w*holes[i*2].w) discard_fragment();
        }
        float3 normal = normalize(faceNormal);
        float3 viewDir=length(u.backgroundTop.xyz)>0.5 ? normalize(u.backgroundTop.xyz):normalize(float3(0,-1,1));
        float3 right=length(u.gridColor.xyz)>0.9 ? normalize(u.gridColor.xyz):
            normalize(cross(abs(viewDir.z)>0.99 ? float3(0,1,0):float3(0,0,1),viewDir));
        float3 up=length(u.edgeColor.xyz)>0.9 ? normalize(u.edgeColor.xyz):normalize(cross(viewDir,right));
        // Broad neutral studio sources follow the view, so recess walls remain readable at any orbit.
        float3 key=normalize(-right*0.65+up*0.85+viewDir*0.75);
        float3 fill=normalize(right*0.9+up*0.15+viewDir*0.25);
        float diffuse=max(dot(normal,key),0.0);
        float secondary=max(dot(normal,fill),0.0);
        float highlightWidth = 1.0 + u.edgeColor.w;
        float fillStrength = 1.0 + u.backgroundTop.w;
        float spec=pow(max(dot(normal,normalize(key+viewDir)),0.0),20.0/(highlightWidth*highlightWidth))*0.19;
        spec+=pow(max(dot(normal,normalize(fill+viewDir)),0.0),10.0)*0.04;
        // Support paint is decided in 3D, so it follows curved surfaces exactly.
        float3 albedo = u.color.rgb;
        int stampCount = int(u.paint.w);
        bool none = false, more = false;
        for (int i = 0; i < stampCount; i++) {
            float3 offset = in.worldPosition-stamps[i].xyz;
            if (dot(offset,offset) <= stamps[i].w*stamps[i].w) { if (stamps[i].w > 0) none = true; else more = true; }
        }
        if (more) albedo = mix(albedo,float3(0.18,0.62,0.30),0.7);
        if (none) albedo = mix(albedo,float3(0.85,0.18,0.16),0.7);
        float3 lit = albedo*(0.11+0.72*diffuse+0.13*secondary*fillStrength)+spec*u.gridColor.w;
        // Fresnel (supports and pad only, plate.w > 0): a slight lift at grazing angles, so the pad still reads
        // against the plate when its top faces away from the light.
        if (u.plate.w > 0) lit += pow(1.0-abs(dot(normal,viewDir)),3.0)*u.plate.w*0.5;
        if (u.plate.z > 0) lit *= u.plate.z; // Overall exposure: Light mode lights parts brighter.
        if (u.holes.z > 0 && !more && !none) {
            // A selected part's rim: faces turned away from the view lean toward the rim colour (accent).
            float rim = pow(1.0-abs(dot(normal,viewDir)),3.0)*u.holes.z;
            lit = mix(lit,u.accent.rgb,clamp(rim,0.0,1.0));
        }
        if (u.holes.y > 1.5 && !more && !none) {
            // 405 nm: a violet glow toward the edges, like light caught inside uncured resin.
            lit += pow(1.0-abs(dot(normal,viewDir)),2.0)*float3(0.42,0.12,1.0)*0.85;
        } else if (u.holes.y > 0.5 && !more && !none) {
            // NERV: keep the studio light's contrast with a deeper orange ramp.
            float3 w = float3(0.2126,0.7152,0.0722);
            float g = dot(lit,w), t = clamp(g/0.42,0.0,1.0);
            float3 orange = float3(1.0,0.20,0.012);
            float3 hue = t < 0.5 ? mix(float3(0.6,0.02,0.0),orange,t*2.0)
                                 : mix(orange,float3(1.0,0.44,0.025),t*2.0-1.0);
            lit = hue*(0.9*g/max(dot(hue,w),0.001));
        }
        if (u.brush.w > 0) {
            // Unlit, about 2.5 pixels wide, so it reads the same on a shadowed underside as on a bright wall.
            float d = distance(in.worldPosition,u.brush.xyz);
            float pixel = max(fwidth(d),0.0001);
            float ring = 1.0-smoothstep(pixel*1.25,pixel*2.0,abs(d-u.brush.w));
            lit = mix(lit,u.paint.xyz,max(ring,d < u.brush.w ? 0.28 : 0.0));
        }
        return float4(lit,u.color.a);
    }
    """
}

/// Small native overlay: all interaction is local to the camera, never a model transform.
@MainActor
final class OrientationCubeView: NSView {
    /// Act on a click even when the window isn't key yet (another app was in front), as a viewport should.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    weak var viewport: ViewportView?
    /// The colour mode's tint for the faces: NERV's warm ramp or 405 nm's violet; nil keeps them grey.
    enum Tint { case warm, violet, clay }
    var tint: Tint? {
        didSet { if oldValue != tint { needsDisplay = true } }
    }
    private func tinted(_ color: NSColor) -> NSColor {
        switch tint { case .warm: Self.warm(color); case .violet: Self.violet(color); case .clay: Self.clay(color); case nil: color }
    }
    /// 405 nm: each face's brightness picks a violet, from deep (#2A0A62) on the darkest faces to lilac (#B67BFF) on
    /// the brightest, like the parts.
    /// Clay: each face's brightness picks a terracotta, from deep (#7A3A22) on the darkest faces to pale (#EBA684) on
    /// the brightest (Light's shades, 0.55 to 0.97).
    static func clay(_ color: NSColor) -> NSColor {
        let t = min(1, max(0, ((color.usingColorSpace(.sRGB)?.redComponent ?? 0.75) - 0.5) / 0.47))
        return NSColor(srgbRed: (0x7A + (0xEB - 0x7A) * t) / 255, green: (0x3A + (0xA6 - 0x3A) * t) / 255,
                       blue: (0x22 + (0x84 - 0x22) * t) / 255, alpha: color.alphaComponent)
    }
    static func violet(_ color: NSColor) -> NSColor {
        let t = min(1, max(0, ((color.usingColorSpace(.sRGB)?.redComponent ?? 0.4) - 0.2) / 0.45))
        return NSColor(srgbRed: (0x2A + (0xB6 - 0x2A) * t) / 255, green: (0x0A + (0x7B - 0x0A) * t) / 255,
                       blue: (0x62 + (0xFF - 0x62) * t) / 255, alpha: color.alphaComponent)
    }
    var lightMode = false {
        didSet { if oldValue != lightMode { needsDisplay = true } }
    }
    /// NERV: each face keeps its brightness and takes a hue from it, red when dark to yellow when bright.
    static func warm(_ color: NSColor) -> NSColor {
        guard let c = color.usingColorSpace(.sRGB) else { return color }
        let g = 0.2126*c.redComponent + 0.7152*c.greenComponent + 0.0722*c.blueComponent
        let t = min(1, max(0, (g-0.2)/0.5))
        let r = 0.75+0.25*t, gr = 0.12+0.6*t*t, b = 0.02+0.06*t
        let scale = g / max(0.2126*r + 0.7152*gr + 0.0722*b, 0.001)
        return NSColor(srgbRed: min(1,r*scale), green: min(1,gr*scale), blue: min(1,b*scale), alpha: c.alphaComponent)
    }
    private var yaw: Float = 0.65, pitch: Float = 0.65
    private var hovered: ViewCube.Face?
    private let scale: Float = 14
    func setAngles(yaw: Float, pitch: Float) {
        guard self.yaw != yaw || self.pitch != pitch else { return }
        self.yaw = yaw; self.pitch = pitch; needsDisplay = true
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved,.mouseEnteredAndExited,.activeInKeyWindow,.inVisibleRect], owner: self))
    }
    private func point(_ p: SIMD2<Float>) -> NSPoint {
        NSPoint(x: bounds.midX+CGFloat(p.x*scale), y: bounds.midY+CGFloat(p.y*scale))
    }
    private func face(at point: NSPoint) -> ViewCube.Face? {
        let p = SIMD2(Float(point.x-bounds.midX)/scale, Float(point.y-bounds.midY)/scale)
        return ViewCube.project(yaw: yaw,pitch: pitch).reversed().first { $0.contains(p) }?.face
    }
    override func draw(_ dirtyRect: NSRect) {
        // Use the same camera basis as the face projection so the axis markers follow orbiting.
        let back = SIMD3(sin(yaw)*cos(pitch), -cos(yaw)*cos(pitch), sin(pitch))
        let right = SIMD3(cos(yaw), sin(yaw), 0)
        let up = simd_cross(back, right)
        let axes: [(String, SIMD3<Float>, NSColor)] = [
            ("X", SIMD3(1,0,0), ViewportAxisPalette.colors[0]),
            ("Y", SIMD3(0,1,0), ViewportAxisPalette.colors[1]),
            ("Z", SIMD3(0,0,1), ViewportAxisPalette.colors[2])
        ]
        let markers = axes.compactMap { label, axis, color -> (String, NSPoint, NSColor, Float)? in
            let projected = SIMD2(simd_dot(axis,right), simd_dot(axis,up))
            guard simd_length(projected) > 0.35 else { return nil }
            let end = point(projected*2.05)
            let line = NSBezierPath()
            line.move(to: point(.zero)); line.line(to: end)
            color.withAlphaComponent(0.85).setStroke(); line.lineWidth = 1.5; line.stroke()
            return (label, end, color, simd_dot(axis,back))
        }.sorted { $0.3 < $1.3 }
        func drawMarker(_ marker: (String, NSPoint, NSColor, Float)) {
            let (text, position, color, _) = marker
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: position.x-7, y: position.y-7, width: 14, height: 14)).fill()
            let label = text as NSString
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10, weight: .medium), .foregroundColor: NSColor.black]
            let size = label.size(withAttributes: attributes)
            label.draw(at: NSPoint(x: position.x-size.width/2, y: position.y-size.height/2), withAttributes: attributes)
        }
        // Rear markers can extend beyond the silhouette, but the cube covers their overlap.
        for marker in markers where marker.3 < 0 { drawMarker(marker) }
        for projection in ViewCube.project(yaw: yaw,pitch: pitch) {
            let path = NSBezierPath()
            path.move(to: point(projection.points[0]))
            for p in projection.points.dropFirst() { path.line(to: point(p)) }; path.close()
            // Lit like the parts in the view: Light mode's are bright (light grey at 1.8× exposure), so its cube is too.
            let shade: CGFloat
            switch projection.face {
            case .top: shade = lightMode ? 0.97 : 0.58
            case .bottom: shade = lightMode ? 0.55 : 0.33
            case .front: shade = lightMode ? 0.74 : 0.34
            case .back: shade = lightMode ? 0.62 : 0.27
            case .left: shade = lightMode ? 0.80 : 0.40
            case .right: shade = lightMode ? 0.60 : 0.22
            }
            let color = NSColor(calibratedWhite: shade, alpha: 1)
            tinted(color).setFill(); path.fill()
            let center = projection.points.reduce(SIMD2<Float>.zero,+)/Float(projection.points.count)
            if projection.face == hovered {
                let inset = NSBezierPath()
                let corners = projection.points.map { point(center+($0-center)*0.64) }
                inset.move(to: corners[0])
                for corner in corners.dropFirst() { inset.line(to: corner) }
                inset.close()
                // Hovered face: a step lighter in Dark; in Light, where faces are already near white, a step darker.
                let highlight = NSColor(calibratedWhite: lightMode ? max(0.45, shade - 0.18) : 0.65, alpha: 1)
                tinted(highlight).setFill(); inset.fill()
            }
        }
        for marker in markers where marker.3 >= 0 { drawMarker(marker) }
    }
    override func mouseMoved(with event: NSEvent) {
        hovered = face(at: convert(event.locationInWindow,from: nil)); needsDisplay = true
        if hovered != nil { NSCursor.pointingHand.set() } else { NSCursor.openHand.set() }
    }
    override func mouseExited(with event: NSEvent) { hovered = nil; needsDisplay = true; NSCursor.arrow.set() }
    override func mouseDown(with event: NSEvent) {
        guard let viewport, let window else { return }
        window.makeFirstResponder(viewport)
        let pressedFace = face(at: convert(event.locationInWindow,from: nil))
        PointerMotion.pressed(event)
        viewport.cameraDrag.begin(window: window, tablet: PointerMotion.isTablet(event)) { [weak self,weak viewport] cancelled in
            guard let self else { return }
            self.hovered = nil; self.needsDisplay = true
            if !cancelled, viewport?.cameraDrag.hasDragged == false, let pressedFace { self.snap(pressedFace) }
        }
    }
    override func mouseDragged(with event: NSEvent) {
        guard let viewport, let delta = viewport.cameraDrag.delta(PointerMotion.delta(event)) else { return }
        viewport.renderer?.camera.orbit(dx: delta.x,dy: delta.y)
        hovered = nil; viewport.needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        viewport?.cameraDrag.finish(cancelled: false)
    }
    private func snap(_ face: ViewCube.Face) {
        viewport?.workspace?.cameraCommand = .init(action: .face(face))
        viewport?.window?.makeFirstResponder(viewport)
    }
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        for face in ViewCube.Face.allCases {
            let item = NSMenuItem(title: face.rawValue.capitalized,action: #selector(selectFace(_:)),keyEquivalent: "")
            item.target = self; item.representedObject = face.rawValue; menu.addItem(item)
        }
        return menu
    }
    @objc private func selectFace(_ sender: NSMenuItem) {
        if let name = sender.representedObject as? String, let face = ViewCube.Face(rawValue: name) { snap(face) }
    }
}

/// X-ray glow colours, linear: black on Light, white on Dark, NERV green #18EC00 for parts and supports alike.
@MainActor
enum XRayInk {
    /// The X-ray ghost's colour: NERV green, a light purple (#D2B4FF) in 405 nm, a deep brown (#5A3424) in Clay,
    /// else black on Light and white on Dark.
    static var part: SIMD3<Float> {
        switch AppTheme.mode {
        case .nerv: linear(24/255, 236/255, 0)
        case .uv: linear(0xD2/255, 0xB4/255, 1)
        case .clay: linear(0x5A/255, 0x34/255, 0x24/255)
        case .light: SIMD3(repeating: 0)
        case .dark: SIMD3(repeating: 1)
        }
    }
    static var supports: SIMD3<Float> { part }
    private static func linear(_ r: Double, _ g: Double, _ b: Double) -> SIMD3<Float> {
        SIMD3(Float(AppTheme.linearChannel(r)), Float(AppTheme.linearChannel(g)), Float(AppTheme.linearChannel(b)))
    }
}

// MARK: X-ray optical depth renderer
// Signed boundary integration: sum(exit distances) - sum(entry distances).
// For a consistently wound closed solid this equals the sum of all paired intervals,
// independent of ordering and layer count. Resolve each object BEFORE adding optical
// depths, preserving its density and avoiding cancellation between separate objects.
// No depth rejection, alpha transparency, ray tracing, or geometry readback.
final class XRayGPU {
    struct Draw {
        var vertices: MTLBuffer
        var indices: MTLBuffer
        var count: Int
        var model: simd_float4x4
        var density: Float
        var surface: Float // brightness added by each surface, strongest edge-on
        var fill: Float    // share of the thickness (optical depth) through the solid
        var rods: MTLBuffer? = nil
        var instanceCount: Int = 0
    }
    struct U {
        var vp: simd_float4x4
        var model: simd_float4x4
        var inverse: simd_float4x4
        var size: SIMD4<Float> // width height object mu unused
        var amounts: SIMD4<Float> // surface fill unused unused
        var settings: SIMD4<Float> // global mu exposure contrast invert
        var effects: SIMD4<Float> // blur grain clipEnabled clipZ
        var ink: SIMD4<Float> // linear rgb of the glow, unused
    }
    private let device: MTLDevice
    private let boundary: MTLRenderPipelineState
    private let boundaryInstanced: MTLRenderPipelineState
    private let integrate: MTLRenderPipelineState
    private let display: MTLRenderPipelineState
    private var lengthsMSAA: MTLTexture?
    private var lengths: MTLTexture?
    private(set) var opticalDepth: MTLTexture?
    init(device: MTLDevice, format: MTLPixelFormat) throws {
        self.device = device
        let library = try device.makeLibrary(source:Self.source,options:nil)
        func pipeline(_ vertex:String,_ fragment:String,_ format:MTLPixelFormat,_ add:Bool) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.rasterSampleCount = fragment == "boundaryFragment" ? 4:1
            d.vertexFunction = library.makeFunction(name:vertex); d.fragmentFunction = library.makeFunction(name:fragment)
            let c = d.colorAttachments[0]!
            c.pixelFormat = format; c.isBlendingEnabled = add
            c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .one
            c.sourceAlphaBlendFactor = .one; c.destinationAlphaBlendFactor = .one
            if fragment == "displayFragment" {
                c.isBlendingEnabled = true
                c.destinationRGBBlendFactor = .oneMinusSourceAlpha
                c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try device.makeRenderPipelineState(descriptor:d)
        }
        boundary = try pipeline("boundaryVertex","boundaryFragment",.rg32Float,true)
        boundaryInstanced = try pipeline("boundaryVertexInstanced","boundaryFragment",.rg32Float,true)
        integrate = try pipeline("screenVertex","integrateFragment",.r32Float,true)
        display = try pipeline("screenVertex","displayFragment",format,false)
    }
    func encode(command:MTLCommandBuffer,pass:MTLRenderPassDescriptor,size:CGSize,vp:simd_float4x4,
                draws:[Draw],density:Float,exposure:Float,contrast:Float,invert:Bool,
                blur:Bool,grain:Bool,clip:Float?,preserveScene:Bool = false,opacity:Float = 1,ink:SIMD3<Float> = SIMD3(1,1,1)) throws {
        // Native drawable resolution at rest AND in motion; four coverage samples per surface.
        let w = max(1,Int(size.width)), h = max(1,Int(size.height))
        if lengths?.width != w || lengths?.height != h {
            func texture(_ format:MTLPixelFormat) -> MTLTexture? {
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:format,width:w,height:h,mipmapped:false)
                d.usage = [.renderTarget,.shaderRead]; d.storageMode = .private
                return device.makeTexture(descriptor:d)
            }
            lengths = texture(.rg32Float); opticalDepth = texture(.r32Float)
            let ms = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rg32Float,width:w,height:h,mipmapped:false)
            ms.textureType = .type2DMultisample; ms.sampleCount = 4
            ms.usage = [.renderTarget]; ms.storageMode = .private
            lengthsMSAA = device.makeTexture(descriptor:ms)
        }
        guard let lengths,let lengthsMSAA,let opticalDepth else { throw ModelError.invalid("Could not allocate X-Ray buffers.") }
        func target(_ texture:MTLTexture,_ clear:Bool) -> MTLRenderPassDescriptor {
            let p = MTLRenderPassDescriptor()
            p.colorAttachments[0].texture = texture; p.colorAttachments[0].loadAction = clear ? .clear : .load
            p.colorAttachments[0].storeAction = .store; p.colorAttachments[0].clearColor = MTLClearColorMake(0,0,0,0)
            return p
        }
        var u = U(vp:vp,model:matrix_identity_float4x4,inverse:vp.inverse,
                  size:SIMD4(Float(w),Float(h),1,0),amounts:SIMD4(0,1,0,0),settings:SIMD4(density*0.035,exposure,contrast,invert ? 1:0),
                  effects:SIMD4(blur ? 1:0,grain ? 1:0,clip == nil ? 0:1,clip ?? 0),ink:SIMD4(ink,0))
        // Always clear, including the empty scene.
        guard let clear = command.makeRenderCommandEncoder(descriptor:target(opticalDepth,true)) else { throw ModelError.invalid("X-Ray encoder unavailable.") }
        clear.endEncoding()
        for draw in draws {
            u.model = draw.model; u.size.z = draw.density; u.amounts = SIMD4(draw.surface,draw.fill,0,0)
            let boundaryPass = target(lengthsMSAA,true)
            boundaryPass.colorAttachments[0].resolveTexture = lengths
            boundaryPass.colorAttachments[0].storeAction = .multisampleResolve
            guard let e = command.makeRenderCommandEncoder(descriptor:boundaryPass) else { throw ModelError.invalid("X-Ray boundary encoder unavailable.") }
            e.setRenderPipelineState(draw.instanceCount > 0 ? boundaryInstanced : boundary); e.setCullMode(.none); e.setFrontFacing(.counterClockwise)
            e.setDepthClipMode(.clamp)
            e.setVertexBytes(&u,length:MemoryLayout<U>.stride,index:1)
            e.setFragmentBytes(&u,length:MemoryLayout<U>.stride,index:1)
            e.setVertexBuffer(draw.vertices,offset:0,index:0)
            if draw.instanceCount > 0, let rods = draw.rods {
                e.setVertexBuffer(rods,offset:0,index:2)
                e.drawIndexedPrimitives(type:.triangle,indexCount:draw.count,indexType:.uint32,indexBuffer:draw.indices,indexBufferOffset:0,instanceCount:draw.instanceCount)
            } else {
                e.drawIndexedPrimitives(type:.triangle,indexCount:draw.count,indexType:.uint32,indexBuffer:draw.indices,indexBufferOffset:0)
            }
            e.endEncoding()
            guard let sum = command.makeRenderCommandEncoder(descriptor:target(opticalDepth,false)) else { throw ModelError.invalid("X-Ray integration encoder unavailable.") }
            sum.setRenderPipelineState(integrate); sum.setFragmentTexture(lengths,index:0)
            sum.setFragmentBytes(&u,length:MemoryLayout<U>.stride,index:1)
            sum.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3); sum.endEncoding()
        }
        // Use only the drawable color attachment: regular mode's depth/plate never occludes radiography.
        let output = MTLRenderPassDescriptor()
        output.colorAttachments[0].texture = pass.colorAttachments[0].texture
        output.colorAttachments[0].loadAction = preserveScene ? .load : .clear;
        output.colorAttachments[0].clearColor = MTLClearColorMake(0,0,0,0); output.colorAttachments[0].storeAction = .store
        guard let e = command.makeRenderCommandEncoder(descriptor:output) else { throw ModelError.invalid("X-Ray display encoder unavailable.") }
        u.size.x = Float(size.width); u.size.y = Float(size.height); u.size.w = opacity
        e.setRenderPipelineState(display); e.setFragmentTexture(opticalDepth,index:0)
        e.setFragmentBytes(&u,length:MemoryLayout<U>.stride,index:1)
        e.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3); e.endEncoding()
    }
    static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct V { float3 position; };
    struct U { float4x4 vp; float4x4 model; float4x4 inverse; float4 size; float4 amounts; float4 settings; float4 effects; float4 ink; };
    struct B { float4 position [[position]]; float3 world; };
    struct S { float4 position [[position]]; };
    struct Frustum { float4 low; float4 high; };
    vertex B boundaryVertex(uint id [[vertex_id]],const device V *v [[buffer(0)]],constant U &u [[buffer(1)]]) {
        float4 world = u.model*float4(v[id].position,1);
        return {u.vp*world,world.xyz};
    }
    vertex B boundaryVertexInstanced(uint id [[vertex_id]],uint inst [[instance_id]],
                                     const device float3 *unit [[buffer(0)]],constant U &u [[buffer(1)]],
                                     const device Frustum *rods [[buffer(2)]]) {
        Frustum f = rods[inst];
        float3 a = f.low.xyz, b = f.high.xyz;
        float3 delta = b - a;
        float len = length(delta);
        float3 axis = len > 1e-6 ? delta / len : float3(0, 0, 1);
        float3 ref = abs(axis.z) < 0.9 ? float3(0, 0, 1) : float3(1, 0, 0);
        float3 side = normalize(cross(axis, ref));
        float3 up = cross(axis, side);
        float3 v = unit[id];
        float r = mix(f.low.w, f.high.w, v.z);
        float3 local = a + axis * (v.z * len) + (side * v.x + up * v.y) * r;
        float4 world = u.model * float4(local, 1);
        return {u.vp * world, world.xyz};
    }
    vertex S screenVertex(uint id [[vertex_id]]) {
        float2 p = float2((id<<1)&2,id&2);
        return {float4(p*2-1,0,1)};
    }
    fragment float2 boundaryFragment(B in [[stage_in]],bool front [[front_facing]],constant U &u [[buffer(1)]]) {
        float2 ndc = float2(in.position.x/u.size.x*2-1,1-in.position.y/u.size.y*2);
        float4 a = u.inverse*float4(ndc,0,1), b = u.inverse*float4(ndc,1,1);
        float3 origin = a.xyz/a.w, end = b.xyz/b.w;
        float3 ray = normalize(end-origin);
        float lo=0, hi=length(end-origin);
        // Clip each signed endpoint to the retained ray interval, which also supplies
        // the missing cap at a slicing plane. Do not merely discard triangles above Z.
        if (u.effects.z>0) {
            if (abs(ray.z)<1e-7) { if(origin.z>u.effects.w) discard_fragment(); }
            else {
                float t=(u.effects.w-origin.z)/ray.z;
                if(ray.z>0) hi=min(hi,t); else lo=max(lo,t);
            }
        }
        if(hi<=lo) discard_fragment();
        float t=dot(in.world-origin,ray);
        float distance = clamp(t,lo,hi)-lo;
        // Thickness (signed, so entries and exits pair up) scaled by fill; each kept surface adds its own glow.
        float3 n=normalize(cross(dfdx(in.world),dfdy(in.world)));
        float surface=(t<lo || t>hi) ? 0.0 : 0.5/max(abs(dot(n,ray)),0.1);
        return float2((front ? -1:1)*distance*u.amounts.y,surface*u.amounts.x);
    }
    fragment float integrateFragment(S in [[stage_in]],texture2d<float> lengths [[texture(0)]],constant U &u [[buffer(1)]]) {
        float2 v=lengths.read(uint2(in.position.xy)).rg;
        // Absolute per-object sum also handles globally reversed mesh winding.
        return (abs(v.x)+v.y)*u.size.z*u.settings.x;
    }
    fragment float4 displayFragment(S in [[stage_in]],texture2d<float> optical [[texture(0)]],constant U &u [[buffer(1)]]) {
        constexpr sampler s(coord::normalized,address::clamp_to_edge,filter::linear);
        float2 uv=in.position.xy/u.size.xy;
        float tau=optical.sample(s,uv).r;
        if(tau<=0) discard_fragment();
        float transmission=exp(-max(tau,0.0));
        if(u.effects.x>0) {
            float2 px=1.0/float2(optical.get_width(),optical.get_height());
            float total=transmission*4;
            total+=exp(-max(optical.sample(s,uv+float2(px.x,0)).r,0.0));
            total+=exp(-max(optical.sample(s,uv-float2(px.x,0)).r,0.0));
            total+=exp(-max(optical.sample(s,uv+float2(0,px.y)).r,0.0));
            total+=exp(-max(optical.sample(s,uv-float2(0,px.y)).r,0.0));
            transmission=total/8;
        }
        float signal=pow(clamp((1-transmission)*exp2(u.settings.y),0.0,1.0),u.settings.z);
        if(u.settings.w>0) signal=1-signal;
        // Stable pixel-locked grain: no temporal shimmer while idle.
        float noise=fract(52.9829189*fract(dot(floor(in.position.xy),float2(0.06711056,0.00583715))))-0.5;
        signal=clamp(signal+noise*(u.effects.y>0 ? 0.012:0.001),0.0,1.0);
        // Ink changes the premultiplied color while density still controls opacity.
        return float4(u.ink.rgb*signal*u.size.w,signal*u.size.w);
    }
    """
}

private enum RenderTrace {
    static let lock = NSLock()
    static func write(_ message:String) {
        lock.lock(); defer { lock.unlock() }
        let path = NSTemporaryDirectory()+"resinroom-render.log"
        if !FileManager.default.fileExists(atPath:path) { FileManager.default.createFile(atPath:path,contents:nil) }
        guard let file = FileHandle(forWritingAtPath:path) else { return }
        defer { try? file.close() }
        if (try? file.seekToEnd()) ?? 0 > 2_000_000 { try? file.truncate(atOffset:0) }
        try? file.write(contentsOf:Data("\(Date().timeIntervalSince1970) \(message)\n".utf8))
    }
}


/// Viewport choices kept between launches.
enum ViewportPreferences {
    static let issueMarksKey = "viewport.showIssueMarks"
    static let buildVolumeKey = "viewport.showBuildVolume"
    static let orthographicKey = "viewport.orthographic"
    static let gridKey = "viewport.showGrid"
    /// The amount beside the pointer while moving, turning or resizing (on by default).
    static let transformValuesKey = "viewport.showTransformValues"
    /// The plate's grid (on by default) and its spacing in mm (10 by default).
    static var showGrid: Bool { UserDefaults.standard.object(forKey: gridKey) as? Bool ?? true }
    static let gridSpacingKey = "viewport.gridSpacing"
    static var gridSpacing: Float { let v = UserDefaults.standard.double(forKey: gridSpacingKey); return v > 0 ? Float(v) : 10 }
    /// The build volume outline (Viewport menu; off by default).
    static var showBuildVolume: Bool { UserDefaults.standard.bool(forKey: buildVolumeKey) }
}
