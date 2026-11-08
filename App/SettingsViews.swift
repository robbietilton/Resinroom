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
                HStack(spacing: 10) {
                    ForEach(AppAppearance.allCases) { mode in
                        VisualChoice(title: mode == .dark ? "Dark (Default)" : mode.title, selected: settings.mode == mode) {
                            settings.mode = mode
                        } preview: { ColorModePreview(mode: mode) }
                    }
                }
            }
            SettingsSection(title: "Interface size") {
                HStack(spacing: 10) {
                    ForEach(InterfaceSize.allCases) { size in
                        VisualChoice(title: size == .small ? "Small (Default)" : size.title, selected: settings.interfaceSize == size) {
                            settings.interfaceSize = size
                        } preview: { InterfaceSizePreview(size: size) }
                    }
                }
            }
        }
        .interfaceFont(12)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AppTheme.background)
    }
}

/// One option in a row of pictures: its preview with the name underneath. The chosen one has a bright border.
private struct VisualChoice<Preview: View>: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    @ViewBuilder let preview: () -> Preview
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                preview()
                    .frame(maxWidth: .infinity).frame(height: 96)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(selected ? AppTheme.label : hovering ? AppTheme.secondaryLabel : AppTheme.propertySeparator, lineWidth: selected ? 2 : 1))
                Text(title).interfaceFont(12, weight: selected ? .medium : nil)
                    .foregroundStyle(selected ? AppTheme.label : AppTheme.secondaryLabel)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .onHover { hovering = $0 }
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A tiny Resinroom in a colour mode's own colours, whichever mode is on now.
private struct ColorModePreview: View {
    let mode: AppAppearance

    private struct Palette {
        let background, panel, line, row, plate, grid, top, left, right, selection: Color
    }
    private var palette: Palette {
        func hex(_ n: UInt32) -> Color { Color(red: Double((n>>16)&255)/255, green: Double((n>>8)&255)/255, blue: Double(n&255)/255) }
        switch mode {
        case .dark: return .init(background: hex(0x000000), panel: hex(0x151515), line: hex(0x2A2A2A), row: hex(0x3A3A3A), plate: hex(0x101010),
                                 grid: hex(0x333333), top: hex(0xABABAD), left: hex(0x6F6F72), right: hex(0x555558), selection: hex(0xCFCFD4))
        case .light: return .init(background: hex(0xF4F4F4), panel: hex(0xFFFFFF), line: hex(0xD9D9D9), row: hex(0xD2D2D2), plate: hex(0xC7C7C7),
                                  grid: hex(0x979797), top: hex(0x8F8F92), left: hex(0x69696C), right: hex(0x515154), selection: hex(0x007AFF))
        case .nerv: return .init(background: hex(0x050200), panel: hex(0x140800), line: hex(0x4A2A08), row: hex(0xB56A12), plate: hex(0x080402),
                                 grid: hex(0x1F9E4D), top: hex(0xABABAD), left: hex(0x6F6F72), right: hex(0x555558), selection: hex(0xFFCC00))
        }
    }

    var body: some View {
        let colors = palette
        Canvas { context, size in
            func fill(_ rect: CGRect, _ color: Color) { context.fill(Path(rect), with: .color(color)) }
            func polygon(_ points: [CGPoint]) -> Path { var path = Path(); path.addLines(points); path.closeSubpath(); return path }
            let bar: CGFloat = 13, side: CGFloat = 40
            fill(CGRect(origin: .zero, size: size), colors.background)
            fill(CGRect(x: 0, y: bar, width: side, height: size.height - bar), colors.panel)
            fill(CGRect(x: 0, y: 0, width: size.width, height: bar), colors.panel)
            fill(CGRect(x: 0, y: bar, width: size.width, height: 1), colors.line)
            fill(CGRect(x: side, y: bar, width: 1, height: size.height - bar), colors.line)
            for row in 0..<3 {
                context.fill(Path(roundedRect: CGRect(x: 7, y: bar + 9 + CGFloat(row) * 12, width: row == 1 ? 19 : 26, height: 4), cornerRadius: 2), with: .color(colors.row))
            }
            let cx = (side + size.width) / 2, cy = bar + (size.height - bar) / 2 + 4
            let hw = min((size.width - side) * 0.42, 62), hh = hw * 0.5
            func at(_ u: CGFloat, _ v: CGFloat, lift: CGFloat = 0) -> CGPoint { CGPoint(x: cx + (u - v) * hw, y: cy + (u + v) * hh - lift) }
            context.fill(polygon([at(-1, -1), at(1, -1), at(1, 1), at(-1, 1)]), with: .color(colors.plate))
            for step in stride(from: CGFloat(-1), through: 1, by: 0.5) {
                var lines = Path()
                lines.move(to: at(step, -1)); lines.addLine(to: at(step, 1))
                lines.move(to: at(-1, step)); lines.addLine(to: at(1, step))
                context.stroke(lines, with: .color(colors.grid), lineWidth: 0.5)
            }
            let r: CGFloat = 0.32, tall: CGFloat = 20
            context.fill(polygon([at(-r, r), at(r, r), at(r, r, lift: tall), at(-r, r, lift: tall)]), with: .color(colors.left))
            context.fill(polygon([at(r, -r), at(r, r), at(r, r, lift: tall), at(r, -r, lift: tall)]), with: .color(colors.right))
            context.fill(polygon([at(-r, -r, lift: tall), at(r, -r, lift: tall), at(r, r, lift: tall), at(-r, r, lift: tall)]), with: .color(colors.top))
            context.stroke(polygon([at(-r, -r, lift: tall), at(r, -r, lift: tall), at(r, -r), at(r, r), at(-r, r), at(-r, r, lift: tall)]),
                           with: .color(colors.selection), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        }
    }
}

/// A row from Objects at this size's real text sizes, whichever size is on now.
private struct InterfaceSizePreview: View {
    let size: InterfaceSize

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "eye").font(.system(size: 12 + size.extra))
            VStack(alignment: .leading, spacing: 3) {
                Text("Bracket").font(.system(size: 12 + size.extra))
                Text("45,578 triangles").font(.system(size: 10 + size.extra)).foregroundStyle(AppTheme.secondaryLabel)
                Text("Supports: Light").font(.system(size: 10 + size.extra)).foregroundStyle(AppTheme.secondaryLabel)
            }
        }
        .lineLimit(1)
        .foregroundStyle(AppTheme.label)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppTheme.controlBackground.opacity(0.5))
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
