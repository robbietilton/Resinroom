import SwiftUI
import AppKit

/// File > Close (⌘W) for Settings and the printer camera. It's off in the workspace, so ⌘W can't close a project.
@MainActor
final class WindowCloser: ObservableObject {
    static let shared = WindowCloser()
    /// The window ⌘W would close: the one in front, if it's marked with `closesWithCommandW`.
    @Published private(set) var target: NSWindow?
    private let windows = NSHashTable<NSWindow>.weakObjects()
    private var observers: [NSObjectProtocol] = []

    private init() {
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] note in
                let window = note.object as? NSWindow
                MainActor.assumeIsolated { self?.becameKey(window) }
            },
            center.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { [weak self] note in
                let window = note.object as? NSWindow
                MainActor.assumeIsolated { if let self, self.target === window { self.target = nil } }
            },
        ]
    }
    func add(_ window: NSWindow) {
        windows.add(window)
        if window.isKeyWindow { becameKey(window) }
    }
    func close() { target?.performClose(nil) }
    private func becameKey(_ window: NSWindow?) {
        let next = window.flatMap { windows.contains($0) ? $0 : nil }
        if target !== next { target = next }
    }
}

struct CloseWindowButton: View {
    @ObservedObject private var closer = WindowCloser.shared
    var body: some View {
        Button("Close") { closer.close() }.keyboardShortcut("w").disabled(closer.target == nil)
    }
}

private struct ClosableWindowMarker: NSViewRepresentable {
    final class Marker: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // After the current view update, which mustn't change published state.
            DispatchQueue.main.async { [weak self] in
                if let window = self?.window { WindowCloser.shared.add(window) }
            }
        }
    }
    func makeNSView(context: Context) -> Marker { Marker() }
    func updateNSView(_ view: Marker, context: Context) {}
}
extension View {
    func closesWithCommandW() -> some View { background(ClosableWindowMarker()) }
}
