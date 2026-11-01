import SwiftUI
import AppKit

/// Shared accent for SwiftUI controls and Metal viewport highlights.
enum AppTheme {
    static let accentRGBA = SIMD4<Float>(0.96, 0.24, 0.075, 1)
    static let accent = Color(red: Double(accentRGBA.x), green: Double(accentRGBA.y), blue: Double(accentRGBA.z))
    static let accentLinearRGBA = SIMD4<Float>(Float(linearChannel(Double(accentRGBA.x))), Float(linearChannel(Double(accentRGBA.y))), Float(linearChannel(Double(accentRGBA.z))), 1)
    static let background = Color.black // #000000
    static let panelHeader = gray(29) // #1D1D1D
    static let panelBackground = gray(21) // #151515
    static let controlBackground = gray(38) // #262626
    static let controlPressed = gray(51)
    static let propertySeparator = gray(36) // #242424
    private static func gray(_ byte: Double) -> Color {
        Color(red: byte/255, green: byte/255, blue: byte/255)
    }
    // Metal's sRGB render target encodes linear shader/clear values back to display RGB.
    static let viewportBackgroundLinear = linearChannel(29.0/255) // Gradient bottom #1D1D1D; top is black.
    static let plateBackgroundLinear = Float(linearChannel(29.0/255)) // #1D1D1D
    private static func linearChannel(_ value: Double) -> Double {
        value <= 0.04045 ? value/12.92 : pow((value+0.055)/1.055, 2.4)
    }
}

/// Reversible visual experiment; shared preference also controls the section-card fills.
struct WorkspacePanelSurface: View {
    @AppStorage("glassPanelsPreview") private var enabled = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var cornerRadius: CGFloat = 0
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius,style: .continuous)
        Group {
            if enabled && !reduceTransparency {
                if #available(macOS 26.0, *) {
                    // One glass surface over the scene: no second blur layer or floating card.
                    Color.clear.glassEffect(.regular.tint(.black.opacity(0.25)),in: shape)
                } else {
                    ZStack { WorkspacePanelBackdrop(); Color.black.opacity(0.18) }.clipShape(shape)
                }
            } else { AppTheme.background }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
private struct WorkspacePanelBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar; view.blendingMode = .withinWindow; view.state = .active
        view.appearance = NSAppearance(named: .vibrantDark)
        return view
    }
    func updateNSView(_ view: NSVisualEffectView,context: Context) {}
}

struct NeutralButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(configuration.isPressed ? AppTheme.controlPressed : AppTheme.controlBackground, in: RoundedRectangle(cornerRadius: 7))
            .opacity(isEnabled ? 1 : 0.4)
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
    var body: some View {
        NativeDropdown(selection: $selection, options: options, label: label)
            .frame(height: 18).frame(maxWidth: .infinity)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(AppTheme.controlBackground, in: RoundedRectangle(cornerRadius: 7))
    }
}

private struct NativeDropdown: NSViewRepresentable {
    @Binding var selection: String
    let options: [DropdownOption]
    let label: String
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
        button.font = .systemFont(ofSize: NSFont.systemFontSize)
        button.contentTintColor = .white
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
        button.isEnabled = isEnabled
        button.setAccessibilityLabel(label)
        button.attributedTitle = NSAttributedString(string: button.title, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
            .foregroundColor: isEnabled ? NSColor.white : NSColor.disabledControlTextColor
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
            let color: NSColor = isEnabled ? .white : .disabledControlTextColor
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
    @StateObject private var workspace = Workspace()
    @StateObject private var printers = PrinterStore(link: PrinterLink())
    @StateObject private var preview = PrintPreview()
    @AppStorage("glassPanelsPreview") private var glassPanelsPreview = true
    var body: some Scene {
        Window("Resinroom", id: "workspace") {
            WorkspaceView(workspace: workspace, printers: printers, preview: preview)
                .ignoresSafeArea(.container, edges: .top)
                .onAppear { delegate.workspace = workspace; workspace.loadMaterials(); printers.resume(); workspace.offerRecovery() }
                .frame(minWidth: 1050, minHeight: 680)
                .preferredColorScheme(.dark)
                .tint(AppTheme.accent)
                .accentColor(AppTheme.accent)
                .buttonStyle(NeutralButtonStyle())
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1400, height: 900)
        .commands { PrintPreviewCommands(preview: preview, workspace: workspace) }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Import Model…", action: workspace.chooseImport).keyboardShortcut("i")
                Button("Open Project…", action: workspace.openProject).keyboardShortcut("o")
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save Project") { workspace.save() }.keyboardShortcut("s")
                Button("Save Project As…") { workspace.save(asNew: true) }.keyboardShortcut("s", modifiers: [.command,.shift])
                Divider()
                Button("Export Print File…", action: workspace.exportPrint).keyboardShortcut("e")
                    .disabled(workspace.objects.isEmpty || workspace.busyMessage != nil)
                Button("Choose Print Template…") { _ = workspace.chooseTemplate() }
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Undo", action: workspace.undo).keyboardShortcut("z").disabled(!workspace.canUndo || workspace.busyMessage != nil)
                Button("Redo", action: workspace.redo).keyboardShortcut("z", modifiers: [.command,.shift]).disabled(!workspace.canRedo || workspace.busyMessage != nil)
            }
            CommandGroup(after: .pasteboard) {
                Button("Duplicate Selected",action: workspace.duplicateFromKeyboard).keyboardShortcut("d")
                    .disabled(workspace.selection.isEmpty || workspace.busyMessage != nil || workspace.tab != .prepare)
            }
            CommandMenu("Viewport") {
                Button("Frame Selected", action: workspace.frameSelection).keyboardShortcut(".", modifiers: [])
                Button("Home") { workspace.cameraCommand = .init(action: .home) }
                Button("Front") { workspace.cameraCommand = .init(action: .front) }
                Button("Right") { workspace.cameraCommand = .init(action: .right) }
                Button("Top") { workspace.cameraCommand = .init(action: .top) }
                Button("Perspective / Orthographic") { workspace.cameraCommand = .init(action: .toggleProjection) }
                Divider()
                Toggle("Glass Panels (Preview)",isOn: $glassPanelsPreview)
            }
        }
    }
}

/// Keep the empty areas of the custom header draggable with native window behavior.
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DragView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            needsLayout = true
        }
        override func layout() {
            super.layout()
            guard let window, !window.styleMask.contains(.fullScreen) else { return }
            // Keep the real macOS buttons, aligned to the same header center as the controls.
            for kind: NSWindow.ButtonType in [.closeButton,.miniaturizeButton,.zoomButton] {
                guard let button = window.standardWindowButton(kind), let host = button.superview else { continue }
                let center = host.convert(NSPoint(x:bounds.midX,y:bounds.midY),from:self)
                var frame = button.frame
                frame.origin.y = (center.y-frame.height/2).rounded()
                if button.frame != frame { button.frame = frame }
            }
        }
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var workspace: Workspace? {
        didSet {
            if let workspace, !pendingOpenURLs.isEmpty {
                let urls = pendingOpenURLs; pendingOpenURLs.removeAll()
                workspace.requestImports(urls)
            }
        }
    }
    private var pendingOpenURLs: [URL] = []
    func application(_ application: NSApplication, open urls: [URL]) {
        NSApp.activate(ignoringOtherApps: true)
        if let workspace { workspace.requestImports(urls) }
        else { pendingOpenURLs.append(contentsOf: urls) }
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
