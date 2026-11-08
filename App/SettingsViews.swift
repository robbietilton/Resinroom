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
/// Shared flat settings cards match the Printers tab.
private struct SettingsSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Text(title).interfaceFont(13, weight: .semibold)
            content
        }.frame(maxWidth:.infinity,alignment:.leading)
            .padding(16).background(AppTheme.panelBackground,in:RoundedRectangle(cornerRadius:12))
    }
}
struct KeyboardSettingsView: View {
    @ObservedObject private var settings = ShortcutSettings.shared
    @StateObject private var recorder = ShortcutRecorder()
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Text("Keyboard Shortcuts").interfaceFont(20, weight: .semibold)
                    Spacer()
                    Button("Restore Defaults") { recorder.stop(); recorder.error = nil; settings.reset() }
                }
                Text("Click a shortcut, then press a key combination. Escape cancels recording. Changes save automatically.")
                    .foregroundStyle(.secondary)
                if let error = recorder.error { Text(error).foregroundStyle(.red) }
            }.padding(.horizontal,24).padding(.top,24)
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    ForEach(["Viewport","Editing","Layers","Files"],id:\.self) { group in
                        SettingsSection(title:group) {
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
                            }
                        }
                    }
                    Text("Move, Rotate and Scale: press once to open the tool, again for instant movement. Shift plus the cycle shortcut cycles backward. X/Y/Z constraints, Shift planes, Enter/Escape, numeric entry and mouse controls stay fixed. Selection works in every tool.")
                        .interfaceFont(11).foregroundStyle(.secondary)
                }.padding(.horizontal,24).padding(.bottom,24)
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }.interfaceFont(12).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .background(AppTheme.background).onDisappear { recorder.stop() }
    }
}
struct AppearanceSettingsView: View {
    @ObservedObject var settings: AppearanceSettings


    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Appearance").interfaceFont(20, weight: .semibold)
            SettingsSection(title: "Color mode") {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(AppAppearance.allCases) { mode in
                        ColorModeChoice(mode: mode, selected: settings.mode == mode) { settings.mode = mode }
                    }
                }
            }
            SettingsSection(title: "Interface size") {
                InterfaceSizeControl(selection: $settings.interfaceSize)
            }
        }
        .interfaceFont(12)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AppTheme.background)
    }
}

/// A small picture of the app in a colour mode's own colours, whichever mode is on now, with its name underneath.
private struct ColorModeChoice: View {
    let mode: AppAppearance
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    private var title: String { mode == .dark ? "Dark (Default)" : mode.title }
    private var colors: (background: UInt32, panel: UInt32, selection: UInt32) {
        switch mode {
        case .dark: (0x000000, 0x1D1D1F, 0xCFCFD4)
        case .light: (0xF4F4F4, 0xFFFFFF, 0x007AFF)
        case .nerv: (0x050200, 0x3A1D04, 0xFFCC00)
        }
    }
    private func color(_ n: UInt32) -> Color { Color(red: Double((n>>16)&255)/255, green: Double((n>>8)&255)/255, blue: Double(n&255)/255) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack(alignment: .topLeading) {
                    color(colors.background)
                    color(colors.panel).frame(width: 15)
                    Rectangle().fill(Color(white: 0.6)).frame(width: 13, height: 13)
                        .overlay(Rectangle().strokeBorder(color(colors.selection), lineWidth: 1.5))
                        .offset(x: 28, y: 12)
                }
                .frame(width: 58, height: 38)
                .clipShape(shape)
                .overlay(shape.strokeBorder(selected ? AppTheme.label : hovering ? AppTheme.secondaryLabel : AppTheme.propertySeparator, lineWidth: selected ? 2 : 1))
                Text(title).interfaceFont(11, weight: selected ? .medium : nil)
                    .foregroundStyle(selected ? AppTheme.label : AppTheme.secondaryLabel)
                    .fixedSize()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Small, medium and large, each drawn as an A of that size.
private struct InterfaceSizeControl: View {
    @Binding var selection: InterfaceSize

    private func letter(_ size: InterfaceSize) -> CGFloat { size == .small ? 12 : size == .medium ? 14 : 16 }
    private func title(_ size: InterfaceSize) -> String { size == .small ? "Small (Default)" : size.title }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(InterfaceSize.allCases) { size in
                Button { selection = size } label: {
                    Text("A").font(.system(size: letter(size), weight: .medium))
                        .foregroundStyle(selection == size ? AppTheme.label : AppTheme.secondaryLabel)
                        .frame(width: 34, height: 26)
                        .background(selection == size ? AppTheme.controlSelection : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(title(size))
                .accessibilityLabel(title(size))
                .accessibilityAddTraits(selection == size ? .isSelected : [])
            }
        }
        .padding(2)
        .background(AppTheme.controlBackground, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .fixedSize()
    }
}

struct UpdatesSettingsView: View {
    private var version: String { Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "Development" }
    private var build: String { Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "—" }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Updates").interfaceFont(20, weight: .semibold)
                .padding(.horizontal, 24).padding(.top, 24)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SettingsSection(title:"Software Update") {
                        VStack(alignment:.leading,spacing:14) {
                            LabeledContent("Installed version",value:"\(version) (\(build))")
                            LabeledContent("Release channel",value:"Development")
                            Divider().overlay(AppTheme.propertySeparator)
                            Text("Automatic updates aren’t connected yet.").interfaceFont(13, weight: .semibold)
                            Text("Sparkle will handle update checks and installation when public releases begin. This build has no update feed configured.").foregroundStyle(.secondary)
                            Toggle("Check for updates automatically",isOn:.constant(false)).disabled(true)
                            Button("Check for Updates…") {}.disabled(true)
                        }
                    }
                    SettingsSection(title:"Release Notes") {
                        VStack(alignment:.leading,spacing:12) {
                            Text("Latest public release notes").interfaceFont(13, weight: .semibold)
                            Text("Release notes will appear here once a public release feed is connected.").foregroundStyle(.secondary)
                            Link("View GitHub Releases",destination:URL(string:"https://github.com/robbietilton/Resinroom/releases")!)
                            Divider().overlay(AppTheme.propertySeparator)
                            Text("Current development changes").interfaceFont(13, weight: .semibold)
                            Text("• Streamlined Move, Rotate and Scale toolbar\n• Editable keyboard shortcuts\n• Printer management, camera and print progress\n• Automatic slice preview and island visualization")
                            Text("Development notes describe this build’s features; they are not published release notes.").interfaceFont(11).foregroundStyle(.secondary)
                        }
                    }
                }.padding(.horizontal, 24).padding(.bottom, 24)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .interfaceFont(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AppTheme.background)
    }
}
