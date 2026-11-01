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

struct NeutralDropdown<Content: View>: View {
    let title: String
    let accessibilityTitle: String
    let content: Content
    @Environment(\.isEnabled) private var isEnabled
    init(_ title: String, label: String, @ViewBuilder content: () -> Content) {
        self.title = title; accessibilityTitle = label; self.content = content()
    }
    var body: some View {
        Menu { content } label: {
            HStack(spacing: 6) {
                Text(title).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold)).frame(width: 10)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(AppTheme.controlBackground, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(RoundedRectangle(cornerRadius: 7))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityLabel(accessibilityTitle).accessibilityValue(title)
    }
}

@main
struct ResinroomApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var workspace = Workspace()
    @StateObject private var printers = PrinterStore(link: PrinterLink())
    @StateObject private var preview = PrintPreview()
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
            CommandMenu("Viewport") {
                Button("Frame Selected", action: workspace.frameSelection).keyboardShortcut(".", modifiers: [])
                Button("Home") { workspace.cameraCommand = .init(action: .home) }
                Button("Front") { workspace.cameraCommand = .init(action: .front) }
                Button("Right") { workspace.cameraCommand = .init(action: .right) }
                Button("Top") { workspace.cameraCommand = .init(action: .top) }
                Button("Perspective / Orthographic") { workspace.cameraCommand = .init(action: .toggleProjection) }
            }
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
