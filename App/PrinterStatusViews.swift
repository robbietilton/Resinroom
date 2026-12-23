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
    /// A connection attempt the user asked for, shown as "Connecting…" until it connects or fails.
    @State private var tryingNow = false
    @State private var triedAt = Date.distantPast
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
        .onChange(of: status.showsStatus) { _, shows in if !shows { popoverOpen = false } }
        .onChange(of: store.link.finishedAttempts) { _, _ in
            if store.link.phase == .online { tryingNow = false; model.localNetworkHelp = nil } // Allowed and connected: nothing left to fix.
            else if tryingNow, !store.searching { finishTry(blocked: store.link.localNetworkBlocked) }
        }
        // Not at its address: "Connecting…" stays while Resinroom looks for it at another one.
        .onChange(of: store.searching) { _, searching in
            if tryingNow, !searching, store.link.phase != .connecting { finishTry(blocked: false) }
        }
    }

    private var height: CGFloat { HeaderControlMetrics.height + 2 * interfaceSize.extra }

    // MARK: Next step

    /// The app keeps trying every few seconds without showing it, so turning the printer on is all it takes. A click tries
    /// straight away and says so: "Connecting…" until it connects (Send to printer) or fails (back to this).
    private var offlineStatus: some View {
        Button {
            guard !tryingNow else { return }
            tryingNow = true
            let started = Date(); triedAt = started
            // Debug states only pretend: an attempt that fails, refused by macOS in "Offline, no Local Network".
            if model.status.isDebug { finishTry(blocked: model.debug == .offlineBlocked); return }
            store.link.connect()
            // Belt and braces: an attempt always ends in online or failed, but never leave the spinner up.
            DispatchQueue.main.asyncAfter(deadline: .now() + ConnectionRetry.attemptTimeout + 2) { if triedAt == started, !store.searching { tryingNow = false } }
        } label: {
            HStack(spacing: 7) {
                if tryingNow { ProgressView().controlSize(.mini) }
                else { Circle().strokeBorder(AppTheme.secondaryLabel, lineWidth: 1).frame(width: 7, height: 7) }
                Text(tryingNow ? "Connecting…" : "Printer offline").interfaceFont(13)
            }
            .foregroundStyle(AppTheme.secondaryLabel)
            .padding(.horizontal, 16).frame(height: height)
        }
        .buttonStyle(SurfaceButtonStyle(background: AppTheme.panelBackground, cornerRadius: HeaderControlMetrics.cornerRadius))
        .help(tryingNow ? "Trying to reach \(store.selected?.name ?? "the printer")…"
              : "\(store.selected?.name ?? "Your printer") isn’t answering. Resinroom keeps checking and connects as soon as it’s on. Click to try now.")
    }

    /// A refusal comes back at once (printer off, or Local Network blocked), so the attempt stays visible for at least
    /// 2 s. When macOS refused it, the viewport then says how to allow it.
    private func finishTry(blocked: Bool) {
        let started = triedAt
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, 2 - Date().timeIntervalSince(started))) {
            guard triedAt == started, tryingNow else { return }
            tryingNow = false
            if blocked { model.localNetworkHelp = UUID() }
        }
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
        .help(plateProblem ?? (resinMissing ? "Choose resin" : store.link.model.canSend
            ? "Check the plate, then send it to the printer and start it."
            : "Check the plate, then save a print file to copy to the printer. Sending to this printer isn’t available yet."))
        .accessibilityHint(plateProblem ?? (resinMissing ? "Choose resin first" : ""))
    }

    // MARK: Status

    private func statusButton(_ status: PrinterStatus) -> some View {
        Button { popoverOpen.toggle() } label: {
            HStack(spacing: 8) {
                StatusGlyph(status: status)
                Text(Self.title(status)).interfaceFont(13)
                if [.sending, .printing, .paused].contains(status.activity) {
                    MiniProgress(value: status.progress ?? 0, dimmed: status.activity == .paused, working: status.starting).frame(width: 56)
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
                                        selected: popoverOpen, steadySelection: true))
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
        case .sending: status.starting ? "Starting" : "Sending"
        case .printing: status.starting ? "Starting" : "Printing"
        case .paused: "Paused"
        case .finished: "Finished"
        case .failed: "Print failed"
        }
    }

    static func detail(_ status: PrinterStatus) -> String? {
        switch status.activity {
        case .idle: return nil
        case .sending: return status.starting ? nil : status.progress.map { "\(Int(($0 * 100).rounded()))%" }
        case .printing:
            if status.starting { return nil }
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
            } else if status.activity == .sending, !status.starting {
                Image(systemName: "arrow.up.circle").foregroundStyle(AppTheme.secondaryLabel)
            } else {
                Circle().fill(.green).frame(width: 7, height: 7)
            }
        }
        .interfaceFont(12)
        .frame(width: 14)
    }
}

/// A thin progress bar. Also used while importing models.
struct MiniProgress: View {
    let value: Double
    var dimmed = false
    var height: CGFloat = 4
    /// The filled part. The printer button is always dark; elsewhere the text colour shows on any background.
    var fill = Color(white: 0.85)
    /// Busy with no number to show (the printer accepting the file and checking itself): a segment slides along.
    var working = false
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                // A faint wash of the text colour, so the empty track shows on any shade the button is in.
                Capsule().fill(AppTheme.label.opacity(0.16))
                if working {
                    TimelineView(.animation) { context in
                        let width = max(geometry.size.width * 0.4, height * 4)
                        let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
                        let eased = t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2
                        Capsule().fill(fill).frame(width: width)
                            .offset(x: -width + (geometry.size.width + width) * eased)
                    }
                } else {
                    Capsule().fill(dimmed ? AppTheme.controlTint : fill)
                        .frame(width: geometry.size.width * min(max(value, 0), 1))
                }
            }
            .clipShape(Capsule())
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
    /// Debug states only pretend the light switches.
    @State private var debugLight = false
    enum CameraState { case off, connecting, on, failed(String) }
    /// Camera or Plate (the picture of what's printing); the camera each time the popover opens.
    @State private var tab = "camera"
    @ObservedObject private var cameraWindow = CameraWindowState.shared
    @Environment(\.openWindow) private var openWindow

    private var printer: PrinterLink { store.link }
    static let width: CGFloat = 340

    var body: some View {
        let status = model.status
        VStack(alignment: .leading, spacing: 12) {
            ForEach(status.alerts) { alert in alertRow(alert) }
            if status.activity == .failed { failureBox(status) }
            if status.activity != .sending {
                Group {
                    if tab == "model" { modelBox(status) }
                    else if cameraWindow.isOpen && !status.isDebug { cameraInWindow }
                    else {
                        cameraBox(status)
                            .overlay(alignment: .topTrailing) { popOutButton(status) }
                            .overlay(alignment: .bottomLeading) { lightButton(status) }
                    }
                }
                .overlay(alignment: .bottomTrailing) { viewSwitch }
            }
            jobSection(status)
            controls(status)
            if status.isDebug {
                Text("Debug data · no printer contact").interfaceFont(11).foregroundStyle(AppTheme.secondaryLabel)
            }
        }
        .padding(14)
        // Asking to stop: everything fades back and a red card rises over Pause/Stop, in the same popover and size.
        .opacity(confirmingStop ? 0.25 : 1)
        .allowsHitTesting(!confirmingStop)
        .overlay {
            if confirmingStop {
                ZStack(alignment: .bottom) {
                    // A click on the dimmed part means keep printing.
                    Color.clear.contentShape(Rectangle()).onTapGesture { confirmingStop = false }
                    stopCard(status).padding(12)
                }
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: confirmingStop)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .themedText()
        // A print that ends on its own while asking has nothing left to stop.
        .onChange(of: status.activity) { _, activity in if ![.printing, .paused].contains(activity) { confirmingStop = false } }
        .onAppear { if cameraWanted, tab == "camera", !cameraWindow.isOpen { startCamera(status) } }
        .onDisappear { stopCamera(status) }
        // The camera only runs while it's on screen.
        .onChange(of: tab) { _, tab in
            if tab == "model" { stopCamera(status) } else if cameraWanted, !cameraWindow.isOpen { startCamera(status) }
        }
        .onChange(of: printer.cameraURL) { _, url in camera.start(url) }
    }

    /// The deep-red question over the Pause/Stop row. Stop print is where Stop was. No keyboard shortcuts: both are clicks
    /// (Esc closes the whole popover, which also keeps printing).
    private func stopCard(_ status: PrinterStatus) -> some View {
        let red = Color(red: 0.90, green: 0.28, blue: 0.24)
        let done = status.progress.map { "\(Int(($0 * 100).rounded()))% done · " } ?? ""
        return VStack(alignment: .leading, spacing: 6) {
            // No icon: the red card and the red button already say "stop".
            Text("Stop this print?").interfaceFont(13, weight: .medium)
            Text(done + "it ends now and can’t be resumed.").interfaceFont(12).foregroundStyle(Color.white.opacity(0.7))
            HStack(spacing: 8) {
                Button { confirmingStop = false } label: {
                    Text("Keep printing").interfaceFont(12).frame(maxWidth: .infinity).frame(height: 32)
                        .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.white.opacity(0.75), lineWidth: 1) }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button { confirmingStop = false; stop(status) } label: {
                    Text("Stop print").interfaceFont(12).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 32)
                        .background(red, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 4)
        }
        .foregroundStyle(.white)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(red: 0.29, green: 0.11, blue: 0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color(red: 0.48, green: 0.18, blue: 0.16), lineWidth: 1) }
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

    /// Plate above Camera, on the picture's bottom-right corner: switches what the box shows.
    private var viewSwitch: some View {
        VStack(spacing: 3) {
            ForEach([("model", "cube", "Plate"), ("camera", "video", "Camera")], id: \.0) { value, symbol, title in
                Button { tab = value } label: {
                    Image(systemName: symbol).interfaceFont(11)
                        .foregroundStyle(Color(white: tab == value ? 1 : 0.75))
                        .frame(width: 24, height: 22)
                        .background(tab == value ? Color.white.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(title)
                .accessibilityLabel(title)
                .accessibilityAddTraits(tab == value ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .padding(7)
    }

    /// The picture of the plate drawn when it was sent; prints started elsewhere have none.
    private func modelBox(_ status: PrinterStatus) -> some View {
        ZStack {
            Color.black
            if let data = status.jobName.flatMap(PrintPreviews.load(for:)), let image = NSImage(data: data) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
            } else {
                cameraMessage("cube", status.isDebug ? "The plate’s picture shows here" : "No picture of this print")
            }
        }
        .frame(maxWidth: .infinity).frame(height: ((Self.width - 28) * 9 / 16).rounded())
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .environment(\.colorScheme, .dark)
        .accessibilityLabel("Picture of what's printing")
    }

    /// While the camera has its own window, the popover points there instead of opening a second stream.
    private var cameraInWindow: some View {
        Button { openWindow(id: CameraWindowState.id); close() } label: {
            ZStack {
                Color.black
                cameraMessage("macwindow", "Showing in its own window\nClick to bring it forward")
            }
            .frame(maxWidth: .infinity).frame(height: ((Self.width - 28) * 9 / 16).rounded())
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .environment(\.colorScheme, .dark)
    }

    /// The printer's light, while the camera is live: it's what makes the picture readable in a dark room.
    @ViewBuilder private func lightButton(_ status: PrinterStatus) -> some View {
        if case .on = cameraState(status), status.isDebug || printer.lightOn != nil {
            let on = status.isDebug ? debugLight : printer.lightOn == true
            Button { if status.isDebug { debugLight.toggle() } else { printer.setLight(!on) } } label: {
                Image(systemName: on ? "lightbulb.fill" : "lightbulb").interfaceFont(11)
                    .foregroundStyle(Color(white: on ? 1 : 0.85))
                    .frame(width: 24, height: 22)
                    .background(on ? Color.white.opacity(0.25) : Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(7)
            .help(on ? "Turn the printer light off" : "Turn the printer light on")
            .accessibilityLabel(on ? "Printer light on" : "Printer light off")
        }
    }

    private func popOutButton(_ status: PrinterStatus) -> some View {
        Button {
            stopCamera(status)
            openWindow(id: CameraWindowState.id)
            close()
        } label: {
            Image(systemName: "arrow.up.left.and.arrow.down.right").interfaceFont(11)
                .foregroundStyle(Color(white: 0.85))
                .frame(width: 24, height: 22)
                .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(7)
        .help("Open the camera in its own window")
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
                MiniProgress(value: status.progress ?? 0, dimmed: status.activity == .paused, height: 5, working: status.starting)
            }
            // No details line at all when there's nothing to say (a Finished noticed after being away).
            if leftLine(status) != nil || rightLine(status) != nil { HStack {
                // One line when it can: a long compensation count drops its total before anything wraps.
                ViewThatFits(in: .horizontal) {
                    Text(leftLine(status) ?? "").lineLimit(1)
                    Text(leftLine(status, short: true) ?? "").lineLimit(1)
                    Text(leftLine(status) ?? "")
                }
                Spacer(minLength: 8)
                Text(rightLine(status) ?? "").lineLimit(1).fixedSize()
            }
            .interfaceFont(11).foregroundStyle(AppTheme.secondaryLabel).monospacedDigit() }
        }
    }

    private func leftLine(_ status: PrinterStatus, short: Bool = false) -> String? {
        switch status.activity {
        case .sending:
            if status.starting { return status.checkProgress ?? "The printer is checking itself before the first layer." }
            guard let sent = status.sentBytes, let total = status.totalBytes else { return "Sending to the printer" }
            return "\(sent.formatted(.byteCount(style: .file))) of \(total.formatted(.byteCount(style: .file)))"
        case .printing:
            if status.starting { return status.checkProgress ?? "The printer is checking itself before the first layer." }
            if let layer = status.compensationLayer {
                return "Bottom compensation · \(layer.formatted())" + (short ? "" : status.totalLayers.map { " / \($0.formatted())" } ?? "")
            }
            return status.checkProgress ?? layerText(status) // "Warming the resin" after a resume.
        case .paused: return status.layer.map { "Paused at layer \($0.formatted())" }
        case .finished: return status.elapsed.map { "Took \(Self.duration($0))" }
        case .failed: return status.elapsed.map { "Ran for \(Self.duration($0))" }
        case .idle: return nil
        }
    }

    private func rightLine(_ status: PrinterStatus) -> String? {
        switch status.activity {
        case .sending: return status.starting ? nil : status.remaining.map { "About \(Int($0.rounded())) s left" }
        case .printing:
            if status.starting { return nil }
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
                controlButton("Cancel", nil, enabled: status.isDebug || !status.starting) {
                    if status.isDebug { model.debug = .ready } else { printer.cancelSending() }
                }
            case .finished, .failed:
                controlButton("Done", nil, enabled: true) { if !status.isDebug { model.markSeen() }; close() }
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
        // The camera window keeps the printer's camera on for itself.
        if !status.isDebug, printer.cameraRequested, !cameraWindow.isOpen { printer.setCameraEnabled(false) }
    }

    static func duration(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }
}

/// Temporary: picks a made-up printer state so every header and popover state can be reviewed without a printer.
/// Lives at the bottom of Objects; delete once the design is settled.
struct PrinterStateDebugSwitcher: View {
    @ObservedObject var model: PrinterStatusModel
    let clearResin: () -> Void
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "ladybug").interfaceFont(11).foregroundStyle(AppTheme.secondaryLabel)
            Picker("Printer state", selection: $model.debug) {
                ForEach(PrinterStatusModel.DebugState.allCases) { state in Text(state.rawValue).tag(state) }
            }
            .labelsHidden().pickerStyle(.menu).controlSize(.small)
        }

        .onChange(of: model.debug) { _, state in
            if state == .noPrinterNoResin { clearResin() }
            // A sample of the notification a finished or failed print sends.
            if state == .finished || state == .failed { PrintNotifications.requestPermission(); PrintNotifications.post(model.status, printer: "Photon P1") }
        }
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
            .opacity(isEnabled ? 1 : 0.35) // Unavailable (Pause during the checks) has to look it.
        }
        .buttonStyle(SurfaceButtonStyle(background: AppTheme.controlBackground, cornerRadius: 8, selected: primary,
                                        hoverBackground: destructive ? AppTheme.destructiveHover : AppTheme.controlPressed, primary: primary))
        .onHover { hovering = $0 }
    }
}
