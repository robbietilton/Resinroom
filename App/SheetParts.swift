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

/// The printer stopped answering and one of its model was found at another address, but it can't say it's the same one.
struct PrinterSuggestionToast: View {
    @ObservedObject var store: PrinterStore
    var body: some View {
        if let suggestion = store.suggestion {
            PrinterSuggestionRow(store: store, suggestion: suggestion)
                .padding(.leading, 14).padding(.trailing, 12).padding(.vertical, 11)
                .background(AppTheme.panelBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(AppTheme.propertySeparator, lineWidth: 1) }
                .themedText()
                .transition(.opacity)
        }
    }
}
/// The question itself, also shown on the printer's card in Settings.
struct PrinterSuggestionRow: View {
    @ObservedObject var store: PrinterStore
    let suggestion: PrinterStore.Suggestion
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Is this your \(suggestion.name)?").interfaceFont(12).lineLimit(1)
                Text("Found at \(suggestion.host)").interfaceFont(11).foregroundStyle(AppTheme.secondaryLabel)
            }
            DialogActionButton(title: "Connect", kind: .plain, action: store.acceptSuggestion)
            Button(action: store.declineSuggestion) { Image(systemName: "xmark").interfaceFont(11).foregroundStyle(AppTheme.secondaryLabel) }
                .buttonStyle(.plain).help("Not my printer")
        }
    }
}

/// A toolbar icon that can't be used right now looks it (Arrange with one part, Auto-Prepare on an empty plate).
struct DimmedWhenDisabled: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    func body(content: Content) -> some View { content.opacity(isEnabled ? 1 : 0.35) }
}

/// Center on plate: a part (cube) on the plate's centre lines. Drawn to sit with the SF Symbols beside it.
struct CenterOnPlateIcon: View {
    var size: CGFloat = 17
    var body: some View {
        Canvas { context, canvas in
            let k = canvas.width / 24
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }
            let style = StrokeStyle(lineWidth: 1.5 * k, lineCap: .round, lineJoin: .round)
            // Centre lines, stopping at the cube so they read as passing behind it.
            var lines = Path()
            lines.move(to: p(12, 2.5)); lines.addLine(to: p(12, 6.5))
            lines.move(to: p(12, 17.5)); lines.addLine(to: p(12, 21.5))
            lines.move(to: p(2.5, 12)); lines.addLine(to: p(7, 12))
            lines.move(to: p(17, 12)); lines.addLine(to: p(21.5, 12))
            context.stroke(lines, with: .foreground, style: StrokeStyle(lineWidth: 1.1 * k, lineCap: .round))
            var cube = Path()
            cube.addLines([p(12, 6.5), p(17, 9.2), p(17, 14.8), p(12, 17.5), p(7, 14.8), p(7, 9.2)]); cube.closeSubpath()
            cube.move(to: p(7, 9.2)); cube.addLine(to: p(12, 11.9)); cube.addLine(to: p(17, 9.2))
            cube.move(to: p(12, 11.9)); cube.addLine(to: p(12, 17.5))
            context.stroke(cube, with: .foreground, style: style)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A menu's footer action (New Custom Resin…): grey text with no fill, filling like the menu's rows on hover, so it
/// reads as part of the menu rather than a separate button.
struct MenuFooterButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { MenuFooterButton(configuration: configuration) }
    private struct MenuFooterButton: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled
        var body: some View {
            let lit = (hovering || configuration.isPressed) && isEnabled
            configuration.label
                .foregroundStyle(lit ? AppTheme.label : AppTheme.secondaryLabel)
                .background(lit ? AppTheme.panelInputHover : .clear, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(RoundedRectangle(cornerRadius: 7))
                .onHover { hovering = $0 }
        }
    }
}










