import SwiftUI
import AppKit
import ResinroomCore

/// A plate check in the export and send sheet: a coloured icon and title, where it is, and a click to go there.
struct CheckRow: View {
    let check: PlateCheck
    let place: String
    let open: () -> Void
    @State private var hovered = false
    var body: some View {
        let tint = check.isError ? Color.red : AppTheme.warning
        Button(action: open) {
            HStack(spacing: 8) {
                Image(systemName: check.isError ? "exclamationmark.octagon" : "exclamationmark.triangle").foregroundStyle(tint)
                Text(check.title).foregroundStyle(tint).lineLimit(1)
                Spacer(minLength: 8)
                Text(place).foregroundStyle(.secondary).lineLimit(1)
                Image(systemName: "chevron.right").interfaceFont(10).foregroundStyle(.secondary)
            }
            .interfaceFont(12)
            .padding(.horizontal, 6).padding(.vertical, 6)
            // No fill at rest: the tiles above are the only boxes. Hover shows it's clickable.
            .background(hovered ? AppTheme.controlBackground.opacity(0.5) : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(check.advice)
    }
}

extension View {
    /// For a sheet: a click on the window behind it closes it, like a popover, instead of only Esc or Cancel.
    func closesOnOutsideClick(_ close: @escaping () -> Void) -> some View { modifier(OutsideClickCloser(close: close)) }
}

private struct OutsideClickCloser: ViewModifier {
    let close: () -> Void
    @State private var monitor: Any?
    func body(content: Content) -> some View {
        content
            .onAppear {
                monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
                    // The window the sheet hangs from; clicks in the sheet itself (its own window) pass through.
                    guard let window = event.window, window.attachedSheet != nil else { return event }
                    close()
                    return nil
                }
            }
            .onDisappear { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }
    }
}

/// Shown after a connection you asked for was refused by macOS: Resinroom isn't allowed on the local network.
struct LocalNetworkToast: View {
    let close: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock").interfaceFont(14).foregroundStyle(AppTheme.warning)
            VStack(alignment: .leading, spacing: 3) {
                Text("Resinroom needs Local Network access").interfaceFont(12)
                Text("Settings → Privacy & Security → Local Network.\nIf it’s already on, toggle it off and on again.")
                    .interfaceFont(11).foregroundStyle(AppTheme.secondaryLabel).fixedSize(horizontal: false, vertical: true)
            }
            DialogActionButton(title: "System Settings", kind: .plain) {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork") {
                    NSWorkspace.shared.open(url)
                }
            }
            Button(action: close) { Image(systemName: "xmark").interfaceFont(11).foregroundStyle(AppTheme.secondaryLabel) }
                .buttonStyle(.plain).help("Close")
        }
        .padding(.leading, 14).padding(.trailing, 12).padding(.vertical, 11)
        .background(AppTheme.panelBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(AppTheme.propertySeparator, lineWidth: 1) }
        .themedText()
    }
}

/// Shows `LocalNetworkToast` while the printer status asks for it, with the slower (8 s) countdown the other toasts use.
struct LocalNetworkToastHost: View {
    @ObservedObject var model: PrinterStatusModel
    var body: some View {
        if let help = model.localNetworkHelp {
            LocalNetworkToast { model.localNetworkHelp = nil }
                .modifier(PreparationCountdown(duration: 8) { if model.localNetworkHelp == help { model.localNetworkHelp = nil } })
                .id(help)
                .transition(.opacity)
        }
    }
}

/// A toolbar icon that can't be used right now looks it (Arrange with one part, Auto-Prepare on an empty plate).
struct DimmedWhenDisabled: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    func body(content: Content) -> some View { content.opacity(isEnabled ? 1 : 0.35) }
}
