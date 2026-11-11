import SwiftUI
import ResinroomCore

/// Whether the camera window is open: the printer popover then shows a pointer to it instead of a second stream.
@MainActor
final class CameraWindowState: ObservableObject {
    static let shared = CameraWindowState()
    static let id = "printerCamera"
    @Published var isOpen = false
}

/// The printer camera in its own window, any size, with the print's progress underneath. The camera runs while the
/// window is open and stops when it closes.
struct PrinterCameraWindow: View {
    @ObservedObject var store: PrinterStore
    @ObservedObject var model: PrinterStatusModel
    @StateObject private var camera = PrinterCamera()

    private var printer: PrinterLink { store.link }

    var body: some View {
        let status = model.status
        VStack(spacing: 0) {
            ZStack {
                Color.black
                PrinterCameraView(camera: camera)
                if !camera.hasFrame {
                    VStack(spacing: 8) {
                        if let error = camera.error ?? printer.cameraError {
                            Image(systemName: "exclamationmark.triangle").interfaceFont(22, weight: .light)
                            Text(error).multilineTextAlignment(.center)
                        } else if printer.phase == .online {
                            ProgressView().controlSize(.small)
                            Text("Connecting to camera…")
                        } else {
                            Image(systemName: "video.slash").interfaceFont(22, weight: .light)
                            Text("The printer isn’t connected")
                        }
                    }
                    .interfaceFont(12).foregroundStyle(Color(white: 0.6)).padding(16)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if camera.hasFrame, let on = printer.lightOn {
                    Button { printer.setLight(!on) } label: {
                        Image(systemName: on ? "lightbulb.fill" : "lightbulb").interfaceFont(12)
                            .foregroundStyle(Color(white: on ? 1 : 0.85))
                            .frame(width: 28, height: 26)
                            .background(on ? Color.white.opacity(0.25) : Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain).padding(10)
                    .help(on ? "Turn the printer light off" : "Turn the printer light on")
                }
            }
            HStack(spacing: 10) {
                if [.sending, .printing, .paused].contains(status.activity) {
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(AppTheme.label.opacity(0.16))
                            Capsule().fill(Color(white: 0.85)).frame(width: geometry.size.width * min(max(status.progress ?? 0, 0), 1))
                        }
                    }
                    .frame(height: 4)
                } else { Spacer() }
                Text([HeaderSendControl.title(status), HeaderSendControl.detail(status)].compactMap { $0 }.joined(separator: " "))
                    .interfaceFont(12).foregroundStyle(AppTheme.secondaryLabel).monospacedDigit().lineLimit(1)
            }
            .padding(.horizontal, 12).frame(height: 34)
            .background(AppTheme.panelBackground)
        }
        .frame(minWidth: 320, minHeight: 240)
        .navigationTitle([store.selected?.name, status.jobName].compactMap { $0 }.joined(separator: " · "))
        .onAppear { CameraWindowState.shared.isOpen = true; start() }
        .onDisappear {
            camera.stop()
            if printer.cameraRequested { printer.setCameraEnabled(false) }
            CameraWindowState.shared.isOpen = false
        }
        .onChange(of: printer.cameraURL) { _, url in camera.start(url) }
        // Reconnected: start again.
        .onChange(of: printer.phase) { _, phase in if phase == .online, !printer.cameraRequested { start() } }
    }

    private func start() {
        guard printer.phase == .online else { return }
        printer.setCameraEnabled(true)
        camera.start(printer.cameraURL)
    }
}
