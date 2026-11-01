import SwiftUI
import AppKit
import ResinroomCore

@MainActor
private final class ShortcutRecorder: ObservableObject {
    @Published var action: ShortcutAction?
    @Published var error: String?
    private var monitor: Any?
    private var observer: NSObjectProtocol?
    func begin(_ action: ShortcutAction) {
        stop(); self.action = action; error = nil
        guard let window = NSApp.keyWindow else { stop(); return }
        observer = NotificationCenter.default.addObserver(forName:NSWindow.didResignKeyNotification,object:window,queue:.main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self,weak window] event in
            let handled = MainActor.assumeIsolated {
                guard let self, let action = self.action,event.window === window else { return false }
                if event.keyCode == 53 { self.stop(); return true }
                guard !event.isARepeat else { return true }
                guard let binding = ShortcutSettings.captured(event) else { self.error = "Enter confirms transforms and cannot be reassigned."; return true }
                if let problem = ShortcutSettings.shared.assign(action,binding) { self.error = problem }
                else { self.stop() }
                return true
            }
            return handled ? nil : event
        }
    }
    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }; observer = nil
        action = nil; error = nil
    }
}
struct KeyboardSettingsView: View {
    @ObservedObject private var settings = ShortcutSettings.shared
    @StateObject private var recorder = ShortcutRecorder()
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text("Keyboard Shortcuts").font(.title2.weight(.semibold))
                Spacer()
                Button("Restore Defaults") { recorder.stop(); recorder.error = nil; settings.reset() }
            }
            Text("Click a shortcut, then press a key combination. Escape cancels recording. Changes save automatically.")
                .foregroundStyle(.secondary)
            if let error = recorder.error { Text(error).foregroundStyle(.red).font(.callout) }
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    ForEach(["Viewport","Editing","Preview","Files"],id:\.self) { group in
                        GroupBox {
                            VStack(spacing:0) {
                                ForEach(ShortcutAction.allCases.filter { $0.group == group }) { action in
                                    HStack {
                                        Text(action.title)
                                        Spacer()
                                        Button(recorder.action == action ? "Press shortcut…" : settings.title(action)) { recorder.begin(action) }
                                            .frame(width:150)
                                        Button { recorder.stop(); recorder.error = nil; _ = settings.assign(action,nil) } label: { Image(systemName:"xmark.circle") }
                                            .buttonStyle(.plain).foregroundStyle(.secondary).help("Clear shortcut")
                                    }.padding(.vertical,7)
                                }
                            }.padding(4)
                        } label: { Text(group).font(.headline) }
                    }
                    Text("Move, Rotate and Scale: press once to open the tool, again for instant movement. Shift plus the cycle shortcut cycles backward. X/Y/Z constraints, Shift planes, Enter/Escape, numeric entry and mouse controls stay fixed. Selection works in every tool.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }.padding(24).onDisappear { recorder.stop() }
    }
}
struct UpdatesSettingsView: View {
    private var version: String { Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "Development" }
    private var build: String { Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "—" }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:20) {
                Text("Updates").font(.title2.weight(.semibold))
                GroupBox {
                    VStack(alignment:.leading,spacing:14) {
                        LabeledContent("Installed version",value:"\(version) (\(build))")
                        LabeledContent("Release channel",value:"Development")
                        Divider()
                        Text("Automatic updates aren’t connected yet.").font(.headline)
                        Text("Sparkle will handle update checks and installation when public releases begin. This build has no update feed configured.").foregroundStyle(.secondary)
                        Toggle("Check for updates automatically",isOn:.constant(false)).disabled(true)
                        Button("Check for Updates…") {}.disabled(true)
                    }.padding(8)
                } label: { Text("Software Update").font(.headline) }
                GroupBox {
                    VStack(alignment:.leading,spacing:12) {
                        Text("Latest public release notes").font(.headline)
                        Text("Release notes will appear here once a public release feed is connected.").foregroundStyle(.secondary)
                        Link("View GitHub Releases",destination:URL(string:"https://github.com/robbietilton/Resinroom/releases")!)
                        Divider()
                        Text("Current development changes").font(.headline)
                        Text("• Streamlined Move, Rotate and Scale toolbar\n• Editable keyboard shortcuts\n• Printer management, camera and print progress\n• Automatic slice preview and island visualization")
                        Text("Development notes describe this build’s features; they are not published release notes.").font(.callout).foregroundStyle(.secondary)
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(8)
                } label: { Text("Release Notes").font(.headline) }
            }.padding(24)
        }
    }
}
