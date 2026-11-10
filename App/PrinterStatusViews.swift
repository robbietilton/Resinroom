import SwiftUI
import ResinroomCore

/// The header's right end: "Send to printer" while the printer is free, the printer's status while there's a print to
/// watch. Clicking the status opens the popover with the camera, progress and controls.
struct HeaderSendControl: View {
    @ObservedObject var store: PrinterStore
    @ObservedObject var model: PrinterStatusModel
    /// Why this plate can't be sent, if it can't (nothing on it, busy, a print file open). The printer can't fix that.
    let plateProblem: String?
    /// No resin chosen: Send is dimmed, and clicking it opens the resin picker.
    let resinMissing: Bool
    let chooseResin: () -> Void
    let send: () -> Void
    @Environment(\.interfaceSize) private var interfaceSize
    @State private var popoverOpen = false
    var body: some View {
        let status = model.status
        Group {
            if status.showsStatus { statusButton(status) }
            else {
                switch status.connection {
                case .noPrinter: EmptyView() // The printer selector already says "Add printer".
                case .offline: offlineStatus
                case .online: sendButton
                }
            }
        }
        .popover(isPresented: $popoverOpen, arrowEdge: .bottom) {
            PrinterStatusPopover(store: store, model: model, close: { popoverOpen = false })
        }
        .onChange(of: popoverOpen) { _, open in if !open { model.markSeen() } }
        .onChange(of: status.showsStatus) { _, shows in if !shows { popoverOpen = false } }
    }

    private var height: CGFloat { HeaderControlMetrics.height + 2 * interfaceSize.extra }

    // MARK: Next step

    /// Not a button: the app keeps trying every few seconds, so turning the printer on is all it takes.
    private var offlineStatus: some View {
        HStack(spacing: 7) {
            Circle().strokeBorder(AppTheme.secondaryLabel, lineWidth: 1).frame(width: 7, height: 7)
            Text("Printer offline").interfaceFont(13)
        }
        .foregroundStyle(AppTheme.secondaryLabel)
        .padding(.horizontal, 16).frame(height: height)
        .background(AppTheme.panelBackground, in: RoundedRectangle(cornerRadius: HeaderControlMetrics.cornerRadius, style: .continuous))
        .help("\(store.selected?.name ?? "Your printer") isn’t answering. Resinroom keeps checking and connects as soon as it’s on.")
        .accessibilityElement(children: .combine)
    }

    private var sendButton: some View {
        Button {
            NSApp.keyWindow?.focusViewport()
            guard plateProblem == nil else { return }
            if resinMissing { chooseResin(); return }
            send()
        } label: {
            // The printer's connection lives here now, as the dot: green means connected and ready.
            HStack(spacing: 8) {
                Circle().fill(.green).frame(width: 7, height: 7)
                Text("Send to printer").interfaceFont(13)
            }
            .padding(.horizontal, 16)
            .frame(height: height)
        }
        .buttonStyle(SurfaceButtonStyle(background: AppTheme.panelBackground, cornerRadius: HeaderControlMetrics.cornerRadius))
        // Dimmed when the plate can't go yet or has no resin; the tooltip says why, and a missing resin opens its picker.
        .opacity(plateProblem == nil && !resinMissing ? 1 : 0.4)
        // Sending over Wi-Fi isn't built yet, so for now this ends in saving a print file.
        .help(plateProblem ?? (resinMissing ? "Choose resin" : "Check the plate, then send it. For now this saves a print file to copy to the printer."))
        .accessibilityHint(plateProblem ?? (resinMissing ? "Choose resin first" : ""))
    }

    // MARK: Status

    private func statusButton(_ status: PrinterStatus) -> some View {
        Button { popoverOpen.toggle() } label: {
            HStack(spacing: 8) {
                StatusGlyph(status: status)
                Text(Self.title(status)).interfaceFont(13)
                if [.sending, .printing, .paused].contains(status.activity) {
                    MiniProgress(value: status.progress ?? 0, dimmed: status.activity == .paused).frame(width: 56)
                }
                if let detail = Self.detail(status) {
                    Text(detail).interfaceFont(13).foregroundStyle(AppTheme.secondaryLabel).monospacedDigit()
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(height: height)
        }
        .buttonStyle(SurfaceButtonStyle(background: AppTheme.panelBackground, cornerRadius: HeaderControlMetrics.cornerRadius,
                                        selected: popoverOpen))
        .overlay {
            if let outline = Self.outline(status) {
                RoundedRectangle(cornerRadius: HeaderControlMetrics.cornerRadius, style: .continuous)
                    .strokeBorder(outline.opacity(0.7), lineWidth: 1).allowsHitTesting(false)
            }
        }
        .help("Show the printer")
        .accessibilityLabel("Printer: \(Self.title(status)) \(Self.detail(status) ?? "")")
    }

    static func title(_ status: PrinterStatus) -> String {
        switch status.activity {
        case .idle: "Ready"
        case .sending: "Sending"
        case .printing: "Printing"
        case .paused: "Paused"
        case .finished: "Finished"
        case .failed: "Print failed"
        }
    }

    static func detail(_ status: PrinterStatus) -> String? {
        switch status.activity {
        case .idle: return nil
        case .sending: return status.progress.map { "\(Int(($0 * 100).rounded()))%" }
        case .printing:
            let percent = status.progress.map { "\(Int(($0 * 100).rounded()))%" }
            let left = status.remaining.map { "\(PrinterStatusPopover.duration($0))" }
            return [percent, left].compactMap { $0 }.joined(separator: " · ")
        case .paused: return status.progress.map { "\(Int(($0 * 100).rounded()))%" }
        case .finished: return status.jobName.map { "· \($0)" }
        case .failed: return status.layer.map { "· layer \($0.formatted())" }
        }
    }

    /// Colour only when something needs you: an alert, a failure, or a finished print you haven't seen.
    static func outline(_ status: PrinterStatus) -> Color? {
        if status.hasError { return .red }
        if status.hasWarning { return AppTheme.warning }
        if status.activity == .finished { return .green }
        return nil
    }
}

private struct StatusGlyph: View {
    let status: PrinterStatus
    var body: some View {
        Group {
            if status.activity == .failed {
                Image(systemName: "xmark.circle").foregroundStyle(.red)
            } else if status.alerts.contains(where: \.isError) {
                Image(systemName: "exclamationmark.octagon").foregroundStyle(.red)
            } else if status.hasWarning {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(AppTheme.warning)
            } else if status.activity == .finished {
                Image(systemName: "checkmark.circle").foregroundStyle(.green)
            } else if status.activity == .paused {
                Image(systemName: "pause.fill").foregroundStyle(AppTheme.warning)
            } else if status.activity == .sending {
                Image(systemName: "arrow.up.circle").foregroundStyle(AppTheme.secondaryLabel)
            } else {
                Circle().fill(.green).frame(width: 7, height: 7)
            }
        }
        .interfaceFont(12)
        .frame(width: 14)
    }
}

private struct MiniProgress: View {
    let value: Double
    var dimmed = false
    var height: CGFloat = 4
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(AppTheme.controlSelection)
                Capsule().fill(dimmed ? AppTheme.controlTint : Color(white: 0.85))
                    .frame(width: geometry.size.width * min(max(value, 0), 1))
            }
        }
        .frame(height: height)
    }
}

/// The printer, while there's a print to watch: alerts first, then the camera, progress and controls.
struct PrinterStatusPopover: View {
    @ObservedObject var store: PrinterStore
    @ObservedObject var model: PrinterStatusModel
    let close: () -> Void
    @StateObject private var camera = PrinterCamera()
    @State private var expandedAlert: String?
    @State private var confirmingStop = false
    /// The camera stays as you left it: on means it starts whenever this popover opens.
    @AppStorage("printerCameraOn") private var cameraWanted = false
    /// Debug states only pretend: off, connecting, then on.
    @State private var debugCamera: CameraState = .off
    @State private var cameraHovered = false
    enum CameraState { case off, connecting, on, failed(String) }
    @Environment(\.openSettings) private var openSettings

    private var printer: PrinterLink { store.link }
    static let width: CGFloat = 340

    var body: some View {
        let status = model.status
        VStack(alignment: .leading, spacing: 12) {
            ForEach(status.alerts) { alert in alertRow(alert) }
            if status.activity == .failed { failureBox(status) }
            if status.activity != .sending { cameraBox(status) }
            jobSection(status)
            controls(status)
            Divider().overlay(AppTheme.propertySeparator).padding(.horizontal, -14)
            HStack {
                if status.isDebug { Text("Debug data · no printer contact").interfaceFont(11).foregroundStyle(AppTheme.secondaryLabel) }
                Spacer()
                Button("Printer settings…") { close(); openSettings() }
                    .buttonStyle(.plain).interfaceFont(12).foregroundStyle(AppTheme.secondaryLabel)
            }
        }
        .padding(14)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .themedText()
        .onAppear { if cameraWanted { startCamera(status) } }
        .onDisappear { stopCamera(status) }
        .onChange(of: printer.cameraURL) { _, url in camera.start(url) }
        .confirmationDialog("Stop this print?", isPresented: $confirmingStop, titleVisibility: .visible) {
            Button("Stop print", role: .destructive) { stop(status) }
            Button("Keep printing", role: .cancel) {}
        } message: { Text("The current print will end. This can’t be undone.") }
    }

    // MARK: Parts

    private func alertRow(_ alert: PrinterStatus.Alert) -> some View {
        let open = expandedAlert == alert.id
        let tint: Color = alert.isError ? .red : AppTheme.warning
        return VStack(alignment: .leading, spacing: 8) {
            Button { expandedAlert = open ? nil : alert.id } label: {
                HStack(spacing: 8) {
                    Image(systemName: alert.isError ? "exclamationmark.octagon" : "exclamationmark.triangle").foregroundStyle(tint)
                    Text(alert.title).interfaceFont(12, weight: .medium).multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    Image(systemName: open ? "chevron.up" : "chevron.down").interfaceFont(10).foregroundStyle(AppTheme.secondaryLabel)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Alerts stay for the whole print; there's nothing to dismiss.
            if open, let detail = alert.detail {
                Text(detail).interfaceFont(12).foregroundStyle(AppTheme.secondaryLabel).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(tint.opacity(0.35), lineWidth: 0.5) }
    }

    private func failureBox(_ status: PrinterStatus) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(status.layer.map { layer in
                "Stopped at layer \(layer.formatted())" + (status.totalLayers.map { " of \($0.formatted())" } ?? "")
            } ?? "The print stopped", systemImage: "xmark.circle")
                .interfaceFont(12, weight: .medium)
            if let failure = status.failure {
                Text(failure).interfaceFont(12).foregroundStyle(AppTheme.secondaryLabel).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func cameraState(_ status: PrinterStatus) -> CameraState {
        if status.isDebug { return debugCamera }
        guard cameraWanted else { return .off }
        if let error = camera.error ?? printer.cameraError { return .failed(error) }
        return camera.hasFrame ? .on : .connecting
    }

    /// Click to turn the camera on (it shows "Connecting…" until the first frame) and click again to turn it off.
    private func cameraBox(_ status: PrinterStatus) -> some View {
        let state = cameraState(status)
        return Button { toggleCamera(status, state) } label: {
            ZStack {
                Color.black
                if !status.isDebug { PrinterCameraView(camera: camera) }
                switch state {
                case .on:
                    if status.isDebug {
                        LinearGradient(colors: [Color(white: 0.22), Color(white: 0.08)], startPoint: .top, endPoint: .bottom)
                        Text("Live camera (debug)").interfaceFont(11).foregroundStyle(Color(white: 0.6))
                    }
                    VStack {
                        HStack(spacing: 5) {
                            Circle().fill(.red).frame(width: 6, height: 6)
                            Text("Live").interfaceFont(11)
                            Spacer()
                            Text("Click to turn off").interfaceFont(11).opacity(cameraHovered ? 1 : 0)
                        }
                        .foregroundStyle(Color(white: 0.85))
                        Spacer()
                    }
                    .padding(8)
                case .connecting:
                    cameraMessage(nil, "Connecting to camera…", spinner: true)
                case .off:
                    cameraMessage("video.slash", "Camera off · click to turn on")
                case .failed(let message):
                    cameraMessage("exclamationmark.triangle", message + "\nClick to try again")
                }
            }
            // Full width at 16:9 always; expanded alerts make the popover taller, never the camera smaller.
            .frame(maxWidth: .infinity).frame(height: ((Self.width - 28) * 9 / 16).rounded())
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { cameraHovered = $0 }
        .environment(\.colorScheme, .dark)
        .accessibilityLabel("Printer camera")
        .accessibilityHint({ if case .off = state { return "Turns the camera on" }; return "Turns the camera off" }())
    }

    private func cameraMessage(_ symbol: String?, _ text: String, spinner: Bool = false) -> some View {
        VStack(spacing: 8) {
            if spinner { ProgressView().controlSize(.small) }
            if let symbol { Image(systemName: symbol).interfaceFont(22, weight: .light) }
            Text(text).interfaceFont(11).multilineTextAlignment(.center)
        }
        .foregroundStyle(Color(white: cameraHovered ? 0.75 : 0.55)).padding(16)
    }

    private func toggleCamera(_ status: PrinterStatus, _ state: CameraState) {
        if status.isDebug {
            if case .off = state {
                debugCamera = .connecting
                Task { try? await Task.sleep(for: .seconds(1.2)); if case .connecting = debugCamera { debugCamera = .on } }
            } else { debugCamera = .off }
            return
        }
        switch state {
        case .off, .failed:
            cameraWanted = true; stopCamera(status); startCamera(status)
        case .connecting, .on:
            cameraWanted = false; stopCamera(status)
        }
    }

    @ViewBuilder private func jobSection(_ status: PrinterStatus) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(status.jobName ?? "Current print").interfaceFont(13, weight: .medium).lineLimit(1).truncationMode(.middle)
                Spacer()
                switch status.activity {
                case .finished: Text("Finished").interfaceFont(12).foregroundStyle(.green)
                case .failed: Text("Failed").interfaceFont(12).foregroundStyle(.red)
                default: Text(status.progress.map { "\(Int(($0 * 100).rounded()))%" } ?? "—")
                        .interfaceFont(12).foregroundStyle(AppTheme.secondaryLabel).monospacedDigit()
                }
            }
            if [.sending, .printing, .paused].contains(status.activity) {
                MiniProgress(value: status.progress ?? 0, dimmed: status.activity == .paused, height: 5)
            }
            HStack {
                Text(leftLine(status) ?? "")
                Spacer()
                Text(rightLine(status) ?? "")
            }
            .interfaceFont(11).foregroundStyle(AppTheme.secondaryLabel).monospacedDigit()
        }
    }

    private func leftLine(_ status: PrinterStatus) -> String? {
        switch status.activity {
        case .sending:
            guard let sent = status.sentBytes, let total = status.totalBytes else { return "Sending to the printer" }
            return "\(sent.formatted(.byteCount(style: .file))) of \(total.formatted(.byteCount(style: .file)))"
        case .printing: return layerText(status)
        case .paused: return status.layer.map { "Paused at layer \($0.formatted())" }
        case .finished: return status.elapsed.map { "Took \(Self.duration($0))" }
        case .failed: return status.elapsed.map { "Ran for \(Self.duration($0))" }
        case .idle: return nil
        }
    }

    private func rightLine(_ status: PrinterStatus) -> String? {
        switch status.activity {
        case .sending: return status.remaining.map { "About \(Int($0.rounded())) s left" }
        case .printing:
            return status.remaining.map { "Done around \(Date().addingTimeInterval($0).formatted(date: .omitted, time: .shortened))" }
        case .paused: return status.remaining.map { "\(Self.duration($0)) left" }
        case .finished, .failed:
            return status.finishedAt.map { "\(status.activity == .finished ? "Done" : "Stopped") at \($0.formatted(date: .omitted, time: .shortened))" }
        case .idle: return nil
        }
    }

    private func layerText(_ status: PrinterStatus) -> String? {
        guard let layer = status.layer else { return nil }
        return "Layer \(layer.formatted())" + (status.totalLayers.map { " / \($0.formatted())" } ?? "")
    }

    @ViewBuilder private func controls(_ status: PrinterStatus) -> some View {
        HStack(spacing: 8) {
            switch status.activity {
            case .printing:
                controlButton("Pause", "pause.fill", enabled: status.isDebug || printer.canPause) { pause(status, true) }
                controlButton("Stop", "stop.fill", destructive: true, enabled: status.isDebug || printer.canStop) { confirmingStop = true }
            case .paused:
                controlButton("Resume", "play.fill", primary: true, enabled: status.isDebug || printer.canResume) { pause(status, false) }
                controlButton("Stop", "stop.fill", destructive: true, enabled: status.isDebug || printer.canStop) { confirmingStop = true }
            case .sending:
                controlButton("Cancel", nil, enabled: true) { if status.isDebug { model.debug = .ready } }
            case .finished, .failed:
                controlButton("Done", nil, enabled: true) { close() }
            case .idle:
                EmptyView()
            }
        }
        if let pending = printer.pendingControl, !status.isDebug {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("\(pending.capitalized) requested…").interfaceFont(11).foregroundStyle(AppTheme.secondaryLabel)
            }
        }
    }

    private func controlButton(_ title: String, _ symbol: String?, primary: Bool = false, destructive: Bool = false,
                               enabled: Bool, action: @escaping () -> Void) -> some View {
        PrinterControlButton(title: title, symbol: symbol, primary: primary, destructive: destructive, action: action)
            .disabled(!enabled)
    }

    // MARK: Actions

    private func pause(_ status: PrinterStatus, _ pausing: Bool) {
        if status.isDebug { model.debug = pausing ? .paused : .printing; return }
        printer.control(pausing ? .pause : .resume)
    }

    private func stop(_ status: PrinterStatus) {
        if status.isDebug { model.debug = .failed; return }
        printer.control(.stop)
    }

    private func startCamera(_ status: PrinterStatus) {
        guard !status.isDebug, printer.phase == .online else { return }
        printer.setCameraEnabled(true)
        camera.start(printer.cameraURL)
    }

    private func stopCamera(_ status: PrinterStatus) {
        camera.stop()
        if !status.isDebug, printer.cameraRequested { printer.setCameraEnabled(false) }
    }

    static func duration(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }
}

/// Temporary: X-ray look for parts, per colour mode. Surface = glow of each wall (1 was the old crisp look),
/// fill = how much thickness shading comes back (1 was the old soft look), ink = the glow's colour.
enum XRayTuning {
    static var surfaceKey: String { "debug.xraySurface." + AppTheme.mode.rawValue }
    static var fillKey: String { "debug.xrayFill." + AppTheme.mode.rawValue }
    static var inkKey: String { "debug.xrayInk." + AppTheme.mode.rawValue }
    static var supportInkKey: String { "debug.xraySupportInk." + AppTheme.mode.rawValue }
    // Defaults are the settled values, so the sliders start where the app is.
    static var defaultSurface: Double { AppTheme.isLight ? 1.0 : 2.0 }
    static var defaultFill: Double { 0.4 }
    /// sRGB, as "r,g,b" from 0 to 1.
    static var defaultInk: String { AppTheme.isNerv ? "0.12,0.62,0.30" : AppTheme.isLight ? "0,0,0" : "1,1,1" }
    static var defaultSupportInk: String { AppTheme.isNerv ? "0.941,0.745,0" : AppTheme.isLight ? "0,0,0" : "1,1,1" }
    static var surface: Double { UserDefaults.standard.object(forKey: surfaceKey) as? Double ?? defaultSurface }
    static var fill: Double { UserDefaults.standard.object(forKey: fillKey) as? Double ?? defaultFill }
    static func rgb(_ text: String) -> SIMD3<Double> {
        let parts = text.split(separator: ",").compactMap { Double($0) }
        return parts.count == 3 ? SIMD3(parts[0], parts[1], parts[2]) : SIMD3(1, 1, 1)
    }
    static var linearInk: SIMD3<Float> { linear(UserDefaults.standard.string(forKey: inkKey) ?? defaultInk) }
    static var linearSupportInk: SIMD3<Float> { linear(UserDefaults.standard.string(forKey: supportInkKey) ?? defaultSupportInk) }
    private static func linear(_ text: String) -> SIMD3<Float> {
        let c = rgb(text)
        return SIMD3(Float(AppTheme.linearChannel(c.x)), Float(AppTheme.linearChannel(c.y)), Float(AppTheme.linearChannel(c.z)))
    }
}

/// Temporary: the X-ray sliders and colour well, stored per colour mode so each can be tuned on its own.
private struct XRayTuningControls: View {
    let mode: AppAppearance
    @AppStorage private var surface: Double
    @AppStorage private var fill: Double
    @AppStorage private var ink: String
    @AppStorage private var supportInk: String
    init(mode: AppAppearance) {
        self.mode = mode
        _surface = AppStorage(wrappedValue: XRayTuning.defaultSurface, XRayTuning.surfaceKey)
        _fill = AppStorage(wrappedValue: XRayTuning.defaultFill, XRayTuning.fillKey)
        _ink = AppStorage(wrappedValue: XRayTuning.defaultInk, XRayTuning.inkKey)
        _supportInk = AppStorage(wrappedValue: XRayTuning.defaultSupportInk, XRayTuning.supportInkKey)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            row("X-ray surface", $surface, 0...4, "Debug: how bright each wall glows in X-ray. 1 was the old crisp look.")
            row("X-ray fill", $fill, 0...1, "Debug: how much soft thickness shading X-ray adds inside parts. 1 was the old soft look.")
            HStack(spacing: 6) {
                Text("X-ray colours").interfaceFont(11).foregroundStyle(AppTheme.secondaryLabel).frame(width: 76, alignment: .leading)
                ColorPicker("Parts", selection: colour($ink), supportsOpacity: false).labelsHidden().controlSize(.mini)
                    .help("Debug: X-ray glow colour for parts in this colour mode.")
                ColorPicker("Supports", selection: colour($supportInk), supportsOpacity: false).labelsHidden().controlSize(.mini)
                    .help("Debug: X-ray glow colour for supports in this colour mode.")
                Text(mode.title).interfaceFont(11).foregroundStyle(AppTheme.secondaryLabel)
                Spacer()
                Button("Reset") {
                    surface = XRayTuning.defaultSurface; fill = XRayTuning.defaultFill
                    ink = XRayTuning.defaultInk; supportInk = XRayTuning.defaultSupportInk
                }
                .controlSize(.mini)
            }
        }
    }
    private func colour(_ stored: Binding<String>) -> Binding<Color> {
        Binding(get: { let c = XRayTuning.rgb(stored.wrappedValue); return Color(.sRGB, red: c.x, green: c.y, blue: c.z) },
                set: { value in
                    guard let c = NSColor(value).usingColorSpace(.sRGB) else { return }
                    stored.wrappedValue = String(format: "%.3f,%.3f,%.3f", c.redComponent, c.greenComponent, c.blueComponent)
                })
    }
    private func row(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ help: String) -> some View {
        HStack(spacing: 6) {
            Text(title).interfaceFont(11).foregroundStyle(AppTheme.secondaryLabel).frame(width: 76, alignment: .leading)
            Slider(value: value, in: range, step: 0.05).controlSize(.mini)
            Text(value.wrappedValue.formatted(.number.precision(.fractionLength(2)))).interfaceFont(11).monospacedDigit()
                .foregroundStyle(AppTheme.secondaryLabel).frame(width: 30, alignment: .trailing)
        }
        .help(help)
    }
}

/// Temporary: picks a made-up printer state so every header and popover state can be reviewed without a printer.
/// Lives at the bottom of Objects; delete once the design is settled.
struct PrinterStateDebugSwitcher: View {
    @ObservedObject var model: PrinterStatusModel
    let clearResin: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 6) {
            Image(systemName: "ladybug").interfaceFont(11).foregroundStyle(AppTheme.secondaryLabel)
            Picker("Printer state", selection: $model.debug) {
                ForEach(PrinterStatusModel.DebugState.allCases) { state in Text(state.rawValue).tag(state) }
            }
            .labelsHidden().pickerStyle(.menu).controlSize(.small)
        }
        // Rebuilt per mode so each mode's stored values show.
        XRayTuningControls(mode: AppTheme.mode).id(AppTheme.mode)
        }

        .onChange(of: model.debug) { _, state in if state == .noPrinterNoResin { clearResin() } }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .help("Debug: preview printer states with made-up data. Nothing is sent to the printer.")
    }
}


/// A button in the printer popover. Stop is red, and hovering it turns it into the red every removing or ending action uses.
private struct PrinterControlButton: View {
    let title: String
    let symbol: String?
    var primary = false
    var destructive = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false
    var body: some View {
        let hot = destructive && hovering && isEnabled
        Button(action: action) {
            Group {
                if let symbol { Label(title, systemImage: symbol) } else { Text(title) }
            }
            .interfaceFont(13)
            .foregroundStyle(hot ? Color.white : destructive ? Color.red.opacity(0.9) : (primary ? AppTheme.primaryLabel : AppTheme.label))
            .frame(maxWidth: .infinity).frame(height: 30)
        }
        .buttonStyle(SurfaceButtonStyle(background: AppTheme.controlBackground, cornerRadius: 8, selected: primary,
                                        hoverBackground: destructive ? AppTheme.destructiveHover : AppTheme.controlPressed, primary: primary))
        .onHover { hovering = $0 }
    }
}
