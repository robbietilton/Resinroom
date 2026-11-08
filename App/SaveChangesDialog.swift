import SwiftUI
import AppKit

/// "Save changes to …?" before closing, quitting or opening another project: Save in the colour mode's accent,
/// then Don't Save and Cancel, stacked full width, with no app icon. Return saves, Escape cancels, ⌘D doesn't save.
@MainActor
enum SaveChangesDialog {
    enum Choice { case save, discard, cancel }

    /// App-modal, for quitting.
    static func run(name: String) -> Choice {
        var choice = Choice.cancel
        let panel = makePanel(name: name) { picked in choice = picked; NSApp.stopModal() }
        panel.over = NSApp.mainWindow ?? NSApp.keyWindow
        panel.center() // In the middle of the app window. A modal run calls `center()` again, with the same result.
        NSApp.runModal(for: panel)
        panel.orderOut(nil)
        return choice
    }

    /// A sheet on `window`, for opening a project from Finder or the Dock without a nested modal loop.
    static func begin(name: String, on window: NSWindow) async -> Choice {
        await withCheckedContinuation { continuation in
            var panel: NSPanel?
            panel = makePanel(name: name) { picked in
                if let panel { window.endSheet(panel) }
                continuation.resume(returning: picked)
            }
            window.beginSheet(panel!)
        }
    }

    private static func makePanel(name: String, choose: @escaping (Choice) -> Void) -> CenteredPanel {
        let panel = CenteredPanel(contentRect: .zero, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        panel.titlebarAppearsTransparent = true; panel.titleVisibility = .hidden
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { panel.standardWindowButton(button)?.isHidden = true }
        panel.isMovableByWindowBackground = true
        var answered = false
        let host = NSHostingView(rootView: SaveChangesView(name: name) { picked in
            guard !answered else { return }
            answered = true; choose(picked)
        }.themedText())
        host.safeAreaRegions = [] // The hidden title bar would otherwise push everything down.
        host.setFrameSize(host.fittingSize)
        panel.contentView = host
        panel.setContentSize(host.fittingSize)
        return panel
    }
}

/// AppKit's `center()` (which a modal run calls) puts a window a third of the way down the screen. This one sits in
/// the middle of the app window instead.
final class CenteredPanel: NSPanel {
    weak var over: NSWindow?
    override func center() {
        guard let frame = over?.frame else { return super.center() }
        setFrameOrigin(NSPoint(x: (frame.midX - self.frame.width / 2).rounded(), y: (frame.midY - self.frame.height / 2).rounded()))
    }
}

private struct SaveChangesView: View {
    let name: String
    let choose: (SaveChangesDialog.Choice) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Save changes to \(name)?").interfaceFont(14, weight: .bold)
                .fixedSize(horizontal: false, vertical: true)
            Text("Your changes will be lost if you don’t save them.").interfaceFont(13)
                .foregroundStyle(AppTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            VStack(spacing: 8) {
                DialogButton(title: "Save", primary: true) { choose(.save) }.keyboardShortcut(.defaultAction)
                DialogButton(title: "Don’t Save") { choose(.discard) }.keyboardShortcut("d", modifiers: .command)
                DialogButton(title: "Cancel") { choose(.cancel) }.keyboardShortcut(.cancelAction)
            }
            .padding(.top, 18)
        }
        .padding(20)
        .frame(width: 260, alignment: .leading)
        .background(AppTheme.panelBackground)
    }
}

private struct DialogButton: View {
    let title: String
    var primary = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).interfaceFont(13, weight: primary ? .semibold : nil)
                .frame(maxWidth: .infinity).frame(height: 28)
        }
        .buttonStyle(SurfaceButtonStyle(background: AppTheme.controlBackground, cornerRadius: 14,
                                        selected: primary, accented: primary))
        .environment(\.interfaceAccent, AppTheme.mode.accent)
    }
}
