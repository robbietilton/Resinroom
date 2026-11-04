import SwiftUI
import AppKit

enum AppAppearance: String, CaseIterable, Identifiable {
    case dark
    case light

    var id: String { rawValue }
    var title: String { self == .dark ? "Dark" : "Light" }
    var colorScheme: ColorScheme { self == .dark ? .dark : .light }
}

@MainActor
final class AppearanceSettings: ObservableObject {
    @Published var mode: AppAppearance {
        didSet {
            UserDefaults.standard.set(mode.rawValue, forKey: "appearanceMode")
            apply()
        }
    }

    init() {
        mode = AppAppearance(rawValue: UserDefaults.standard.string(forKey: "appearanceMode") ?? "") ?? .dark
        apply()
    }

    private func apply() {
        NSApplication.shared.appearance = NSAppearance(named: mode == .dark ? .darkAqua : .aqua)
    }
}

/// Shared accent for SwiftUI controls and Metal viewport highlights.
enum AppTheme {
    static let accentRGBA = SIMD4<Float>(0.96, 0.24, 0.075, 1)
    static let accent = Color(red: Double(accentRGBA.x), green: Double(accentRGBA.y), blue: Double(accentRGBA.z))
    static let accentLinearRGBA = SIMD4<Float>(Float(linearChannel(Double(accentRGBA.x))), Float(linearChannel(Double(accentRGBA.y))), Float(linearChannel(Double(accentRGBA.z))), 1)
    static var isLight: Bool { UserDefaults.standard.string(forKey: "appearanceMode") == "light" }
    static let background = surface(light: 246, dark: 0)
    static let panelHeader = surface(light: 231, dark: 26)
    static let panelBackground = surface(light: 255, dark: 21)
    static let controlBackground = surface(light: 226, dark: 38)
    static let panelInputBackground = surface(light: 237, dark: 32)
    static let panelInputHover = surface(light: 223, dark: 42)
    static let controlPressed = surface(light: 210, dark: 51)
    static let propertySeparator = surface(light: 214, dark: 36)
    static let warning = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? .systemYellow : NSColor(calibratedRed: 0.55, green: 0.33, blue: 0, alpha: 1)
    })
    static let subtleSurface = Color.primary.opacity(0.08)
    static let pressedOverlay = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor.white.withAlphaComponent(0.24)
            : NSColor.black.withAlphaComponent(0.12)
    })
    static let textColor = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .white : NSColor(calibratedWhite: 0.12, alpha: 1)
    }

    private static func surface(light: CGFloat, dark: CGFloat) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let value = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(calibratedWhite: value / 255, alpha: 1)
        })
    }
    // Metal's sRGB render target encodes linear shader/clear values back to display RGB.
    static let viewportBackgroundLinear = linearChannel(29.0/255) // Gradient bottom #1D1D1D; top is black.
    static let plateBackgroundLinear = Float(linearChannel(29.0/255)) // #1D1D1D
    private static func linearChannel(_ value: Double) -> Double {
        value <= 0.04045 ? value/12.92 : pow((value+0.055)/1.055, 2.4)
    }
}

/// Shared hover/press feedback without changing a control's sizing.
private struct ButtonSurface: ViewModifier {
    let background: Color
    let cornerRadius: CGFloat
    var selected = false
    var pressed = false
    var hoverBackground: Color = AppTheme.controlPressed
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false
    private var fill: Color {
        if !enabled { return selected ? AppTheme.accent : background }
        if selected {
            return pressed ? Color(red:0.82,green:0.19,blue:0.05) :
                (hovered ? Color(red:1,green:0.30,blue:0.12) : AppTheme.accent)
        }
        return pressed ? AppTheme.pressedOverlay : (hovered ? hoverBackground : background)
    }
    func body(content: Content) -> some View {
        content
            .background(fill,in:RoundedRectangle(cornerRadius:cornerRadius,style:.continuous))
            .contentShape(RoundedRectangle(cornerRadius:cornerRadius,style:.continuous))
            .onHover { hovered = $0 }
    }
}
struct SurfaceButtonStyle: ButtonStyle {
    var background: Color = .clear
    var cornerRadius: CGFloat = 7
    var selected = false
    var hoverBackground: Color = AppTheme.controlPressed
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(selected ? Color.white : Color.primary)
            .modifier(ButtonSurface(background:background,cornerRadius:cornerRadius,
                                                    selected:selected,pressed:configuration.isPressed,hoverBackground:hoverBackground))
    }
}
struct NeutralButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary)
            .padding(.horizontal,10).padding(.vertical,5)
            .modifier(ButtonSurface(background:AppTheme.controlBackground,cornerRadius:7,pressed:configuration.isPressed))
            .opacity(isEnabled ? 1 : 0.4)
    }
}

/// Uses the exact app accent instead of the native switch's appearance-dependent tint.
struct AccentSwitchStyle: ToggleStyle {
    @Environment(\.controlSize) private var controlSize
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let width: CGFloat = controlSize == .mini ? 32 : 42
        let height: CGFloat = controlSize == .mini ? 18 : 24
        Button {
            configuration.isOn.toggle()
        } label: {
            Capsule()
                .fill(configuration.isOn ? AppTheme.accent : AppTheme.controlPressed)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle()
                        .fill(Color.white)
                        .shadow(color: .black.opacity(0.12), radius: 1, y: 1)
                        .frame(width: height - 4, height: height - 4)
                        .padding(2)
                }
                .frame(width: width, height: height)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.4)
        .animation(.easeInOut(duration: 0.12), value: configuration.isOn)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(.switch)
        }
    }
}

struct DropdownOption: Equatable {
    let value: String
    let title: String
    init(_ value: String, _ title: String? = nil) { self.value = value; self.title = title ?? value }
}

/// Keep the previous native popup appearance/behavior; only draw its arrow at the trailing edge.
struct NeutralDropdown: View {
    @Binding var selection: String
    let options: [DropdownOption]
    let label: String
    var fontSize: CGFloat = NSFont.systemFontSize
    var body: some View {
        NativeDropdown(selection: $selection, options: options, label: label,fontSize:fontSize)
            .frame(height: 18).frame(maxWidth: .infinity)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .modifier(PanelInputSurface())
    }
}

/// Quiet input fill with restrained pointer and keyboard-focus feedback.
struct PanelInputSurface: ViewModifier {
    var focused = false
    @State private var hovered = false
    @Environment(\.isEnabled) private var enabled
    func body(content: Content) -> some View {
        content
            .background(enabled && hovered ? AppTheme.panelInputHover : AppTheme.panelInputBackground,
                        in: RoundedRectangle(cornerRadius:7,style:.continuous))
            .overlay {
                RoundedRectangle(cornerRadius:7,style:.continuous)
                    .strokeBorder(enabled && focused ? AppTheme.accent : Color.clear,lineWidth:1)
                    .allowsHitTesting(false)
            }
            .onHover { hovered = $0 }
    }
}

private struct NativeDropdown: NSViewRepresentable {
    @Binding var selection: String
    let options: [DropdownOption]
    let label: String
    let fontSize: CGFloat
    @Environment(\.isEnabled) private var isEnabled
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        let cell = TrailingArrowCell(textCell: "", pullsDown: false)
        cell.arrowPosition = .noArrow
        cell.alignment = .left
        cell.lineBreakMode = .byTruncatingTail
        cell.usesSingleLineMode = true
        button.cell = cell
        button.isBordered = false
        button.font = .systemFont(ofSize: fontSize)
        button.contentTintColor = AppTheme.textColor
        button.setContentHuggingPriority(.defaultLow, for: .horizontal)
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        button.target = context.coordinator; button.action = #selector(Coordinator.choose(_:))
        return button
    }
    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.lastOptions != options {
            let menu = NSMenu()
            menu.autoenablesItems = false
            for (index, option) in options.enumerated() {
                let item = NSMenuItem(title: option.title, action: nil, keyEquivalent: "")
                item.tag = index; menu.addItem(item)
            }
            button.menu = menu
            context.coordinator.lastOptions = options
        }
        button.selectItem(at: options.firstIndex { $0.value == selection } ?? 0)
        button.font = .systemFont(ofSize:fontSize)
        button.isEnabled = isEnabled
        button.setAccessibilityLabel(label)
        button.attributedTitle = NSAttributedString(string: button.title, attributes: [
            .font: NSFont.systemFont(ofSize: fontSize),
            .foregroundColor: isEnabled ? AppTheme.textColor : NSColor.disabledControlTextColor
        ])
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSPopUpButton, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? nsView.fittingSize.width, height: 18)
    }
    final class Coordinator: NSObject {
        var parent: NativeDropdown
        var lastOptions: [DropdownOption] = []
        init(_ parent: NativeDropdown) { self.parent = parent }
        @objc func choose(_ sender: NSPopUpButton) {
            let index = sender.indexOfSelectedItem
            guard parent.options.indices.contains(index) else { return }
            parent.selection = parent.options[index].value
        }
    }
    private final class TrailingArrowCell: NSPopUpButtonCell {
        override func titleRect(forBounds rect: NSRect) -> NSRect {
            var title = super.titleRect(forBounds: rect)
            title.size.width = max(0, rect.maxX-14-title.minX)
            return title
        }
        override func draw(withFrame rect: NSRect, in controlView: NSView) {
            super.draw(withFrame: rect, in: controlView)
            let color: NSColor = isEnabled ? AppTheme.textColor : .disabledControlTextColor
            let arrow = NSImage(systemSymbolName: "chevron.up.chevron.down", accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [color]))
            arrow?.draw(in: NSRect(x: rect.maxX-10, y: rect.midY-6, width: 9, height: 12),
                        from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }
}

@main
struct ResinroomApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var appearance = AppearanceSettings()
    @StateObject private var workspace = Workspace()
    @StateObject private var printers = PrinterStore(link: PrinterLink())
    @StateObject private var preview = PrintPreview()
    var body: some Scene {
        Window("Resinroom", id: "workspace") {
            WorkspaceView(workspace: workspace, printers: printers, preview: preview)
                .ignoresSafeArea(.container, edges: .top)
                .onAppear {
                    delegate.workspace = workspace
                    workspace.loadMaterials(); printers.resume()
                    if !delegate.hasPendingOpenRequests { workspace.offerRecovery() }
                }
                .frame(minWidth: 1050, minHeight: 680)
                .preferredColorScheme(appearance.mode.colorScheme)
                .tint(AppTheme.accent)
                .accentColor(AppTheme.accent)
                .buttonStyle(NeutralButtonStyle())
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1400, height: 900)
        .commands { PrintPreviewCommands(preview: preview, workspace: workspace) }
        .commands {
            CommandGroup(replacing: .systemServices) {}
            CommandGroup(replacing: .newItem) {
                Button("Import Model…", action: workspace.chooseImport).configuredShortcut(.importModel)
                Button("Open Project…", action: workspace.openProject).configuredShortcut(.openProject)
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save Project") { workspace.save() }.configuredShortcut(.saveProject)
                Button("Save Project As…") { workspace.save(asNew: true) }.configuredShortcut(.saveAs)
                Divider()
                Button("Export Print File…", action: workspace.exportPrint).configuredShortcut(.exportPrint)
                    .disabled(workspace.visibleObjects.isEmpty || workspace.busyMessage != nil)
                Button("Choose Print Template…") { _ = workspace.chooseTemplate() }
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Undo", action: workspace.undo).configuredShortcut(.undo).disabled(!workspace.canUndo || workspace.busyMessage != nil)
                Button("Redo", action: workspace.redo).configuredShortcut(.redo).disabled(!workspace.canRedo || workspace.busyMessage != nil)
            }
            CommandGroup(after: .pasteboard) {
                Button("Delete Selected",action:workspace.deleteFromKeyboard).configuredShortcut(.deleteSelection)
                    .disabled(workspace.selection.isEmpty || workspace.busyMessage != nil || workspace.tab != .prepare)
                Button("Duplicate Selected",action: workspace.duplicateFromKeyboard).configuredShortcut(.duplicate)
                    .disabled(workspace.selection.isEmpty || workspace.busyMessage != nil || workspace.tab != .prepare)
            }
            CommandGroup(after: .sidebar) {
                Picker("Appearance", selection: $appearance.mode) {
                    ForEach(AppAppearance.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
            }
            CommandMenu("Viewport") {
                Button("Frame Selected", action: workspace.frameSelection).configuredShortcut(.frame)
                Button("Home") { workspace.cameraCommand = .init(action: .home) }
                Button("Front") { workspace.cameraCommand = .init(action: .front) }.configuredShortcut(.cameraFront)
                Button("Right") { workspace.cameraCommand = .init(action: .right) }.configuredShortcut(.cameraRight)
                Button("Top") { workspace.cameraCommand = .init(action: .top) }.configuredShortcut(.cameraTop)
                Button("Perspective / Orthographic") { workspace.cameraCommand = .init(action: .toggleProjection) }.configuredShortcut(.projection)
            }
        }
        Settings {
            TabView {
                PrinterSettingsView(store:printers,printer:printers.link)
                    .tabItem { Label("Printers",systemImage:"printer") }
                KeyboardSettingsView().tabItem { Label("Keyboard Shortcuts",systemImage:"keyboard") }
                UpdatesSettingsView().tabItem { Label("Updates",systemImage:"arrow.down.circle") }
            }.frame(width:760,height:560)
                .preferredColorScheme(appearance.mode.colorScheme).tint(AppTheme.accent)
                .buttonStyle(NeutralButtonStyle())
        }
    }
}

/// Keep the empty areas of the custom header draggable with native window behavior.
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var workspace: Workspace? {
        didSet {
            if workspace != nil, !pendingOpenURLs.isEmpty {
                let urls = pendingOpenURLs; pendingOpenURLs.removeAll()
                queueOpen(urls)
            }
        }
    }
    private var pendingOpenURLs: [URL] = []
    private var queuedOpenDeliveries = 0
    var hasPendingOpenRequests: Bool { queuedOpenDeliveries > 0 || !pendingOpenURLs.isEmpty }
    private func queueOpen(_ urls: [URL]) {
        queuedOpenDeliveries += 1
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            defer { self.queuedOpenDeliveries -= 1 }
            if let workspace = self.workspace { workspace.openFiles(urls) }
            else { self.pendingOpenURLs.append(contentsOf: urls) }
        }
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        NSApp.activate(ignoringOtherApps: true)
        // Return from the OS open event before presenting sheets or publishing a new scene.
        queueOpen(urls)
    }
    func application(_ application: NSApplication, openFiles filenames: [String]) {
        self.application(application,open: filenames.map { URL(fileURLWithPath: $0) })
        application.reply(toOpenOrPrint: .success)
    }
    /// Posted by `Scripts/quit.swift --discard` so a rebuild can relaunch without prompts (the user's standing preference).
    static let discardAndQuit = Notification.Name("com.robbietilton.Resinroom.discardAndQuit")
    private var discarding = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Apply the bundled artwork directly; development builds can retain a stale Dock icon.
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let icon = NSImage(contentsOf: url) {
            NSApp.applicationIconImage = icon
        }
        DistributedNotificationCenter.default().addObserver(forName: Self.discardAndQuit, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                self.discarding = true
                if NSApp.modalWindow != nil { NSApp.abortModal() } // Close any open dialog first.
                DispatchQueue.main.async { NSApp.terminate(nil) }
            }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if discarding { workspace?.cancelJob(); workspace?.clearRecovery(); return .terminateNow }
        if workspace?.busyMessage != nil {
            let alert = NSAlert(); alert.messageText = "An operation is still running"
            alert.informativeText = "Wait for it to finish, or cancel the import before quitting."
            alert.runModal(); return .terminateCancel
        }
        guard workspace?.confirmDiscard() != false else { return .terminateCancel }
        workspace?.clearRecovery() // Saved or deliberately discarded: nothing to recover next launch.
        return .terminateNow
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// A docked divider keeps sidebar resizing separate from viewport navigation.
/// A resize follows an absolute pointer in the window, never the moving divider's local space.
struct SidebarResizeDrag {
    let initialWidth: Double
    let initialPointerX: Double
    let range: ClosedRange<Double>
    let trailing: Bool
    let displayScale: Double

    var restoredWidth: Double { min(range.upperBound, max(range.lowerBound, initialWidth)) }
    func proposedWidth(at pointerX: Double) -> Double {
        restoredWidth + (pointerX - initialPointerX) * (trailing ? -1 : 1)
    }
    func shouldCollapse(at pointerX: Double) -> Bool { proposedWidth(at: pointerX) < range.lowerBound - 48 }
    func width(at pointerX: Double) -> Double {
        let value = min(range.upperBound, max(range.lowerBound, proposedWidth(at: pointerX)))
        let scale = max(1, displayScale)
        return min(range.upperBound, max(range.lowerBound, (value * scale).rounded() / scale))
    }
}

struct SidebarResizeHandle: View {
    @Binding var width: Double
    let range: ClosedRange<Double>
    let trailing: Bool
    let label: String
    let collapse: () -> Void
    @Environment(\.displayScale) private var displayScale
    @GestureState private var pressed = false
    @State private var drag: SidebarResizeDrag?
    @State private var hovered = false
    @State private var cursorPushed = false
    private var highlighted: Bool { pressed || hovered }

    var body: some View {
        Rectangle()
            .fill(highlighted ? Color(white: 0.88) : AppTheme.propertySeparator)
            .frame(width: 1)
            .frame(width: 5)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .updating($pressed) { _, state, transaction in
                    transaction.disablesAnimations = true
                    state = true
                }
                .onChanged { value in
                    if drag == nil {
                        drag = SidebarResizeDrag(initialWidth: width, initialPointerX: value.startLocation.x,
                                                 range: range, trailing: trailing, displayScale: displayScale)
                    }
                    guard let next = drag?.width(at: value.location.x), next != width else { return }
                    var transaction = Transaction(); transaction.disablesAnimations = true
                    withTransaction(transaction) { width = next }
                }
                .onEnded { value in
                    if let drag, drag.shouldCollapse(at: value.location.x) {
                        var transaction = Transaction(); transaction.disablesAnimations = true
                        withTransaction(transaction) { width = drag.restoredWidth; collapse() }
                    }
                    drag = nil
                })
            .onHover { hovered = $0 }
            .onChange(of: pressed) { _, active in
                if !active { drag = nil } // Also resets on cancellation, not only mouse-up.
            }
            .onChange(of: highlighted) { _, active in
                guard active != cursorPushed else { return }
                cursorPushed = active
                if active { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .onDisappear {
                if cursorPushed { NSCursor.pop(); cursorPushed = false }
                hovered = false; drag = nil
            }
            .accessibilityLabel(label)
            .accessibilityValue("\(Int(width)) points")
            .accessibilityAction(named: "Collapse sidebar", collapse)
            .accessibilityAdjustableAction { direction in
                let delta: Double
                switch direction {
                case .increment: delta = 10
                case .decrement: delta = -10
                @unknown default: return
                }
                var transaction = Transaction(); transaction.disablesAnimations = true
                withTransaction(transaction) { width = min(range.upperBound, max(range.lowerBound, width + delta)) }
            }
    }
}


/// The reopen affordance occupies the same docked edge as its collapsed panel.
struct CollapsedSidebarRail: View {
    static let width: CGFloat = 32
    let trailing: Bool
    let title: String
    let expand: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Button(action: expand) {
                Image(systemName: trailing ? "sidebar.right" : "sidebar.left")
                    .font(.system(size: 14)).foregroundStyle(.secondary)
                    .frame(width: 28, height: 30).contentShape(Rectangle())
            }
            .buttonStyle(SurfaceButtonStyle(cornerRadius: 6))
            .accessibilityLabel("Show " + title)
            .help("Show " + title)
            .padding(.top, 6)
            Spacer(minLength: 0)
        }
        .frame(width: Self.width).frame(maxHeight: .infinity)
        .background(AppTheme.background)
        .overlay(alignment: trailing ? .leading : .trailing) {
            Rectangle().fill(AppTheme.propertySeparator).frame(width: 1).allowsHitTesting(false)
        }
    }
}
