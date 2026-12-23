// Checks which windows File > Close (⌘W) applies to. No window is shown. From the repository root:
//   d=$(mktemp -d); cp App/WindowCloser.swift $d/; cp Scripts/check-window-close.swift $d/main.swift
//   swiftc -swift-version 6 $d/WindowCloser.swift $d/main.swift -o $d/check && $d/check
import AppKit
import SwiftUI

@MainActor func run() {
    _ = NSApplication.shared
    func window(_ view: some View) -> NSWindow {
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.contentView?.layoutSubtreeIfNeeded()
        return window
    }
    func post(_ name: Notification.Name, _ window: NSWindow) { NotificationCenter.default.post(name: name, object: window) }
    let closer = WindowCloser.shared
    let workspace = window(Text("Workspace")), settings = window(Text("Settings").closesWithCommandW())
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    post(NSWindow.didBecomeKeyNotification, workspace); precondition(closer.target == nil, "Never the workspace")
    post(NSWindow.didResignKeyNotification, workspace)
    post(NSWindow.didBecomeKeyNotification, settings); precondition(closer.target === settings)
    var closed = 0
    let observer = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: settings, queue: nil) { _ in
        MainActor.assumeIsolated { closed += 1 }
    }
    closer.close(); precondition(closed == 1, "Settings closes")
    post(NSWindow.didResignKeyNotification, settings); precondition(closer.target == nil)
    post(NSWindow.didBecomeKeyNotification, workspace); closer.close(); precondition(closer.target == nil && closed == 1)
    NotificationCenter.default.removeObserver(observer)
    print("Close window passed")
}
MainActor.assumeIsolated { run() }
