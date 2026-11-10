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
