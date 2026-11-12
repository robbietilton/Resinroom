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
                    Text("Shortcuts").interfaceFont(20, weight: .semibold)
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
/// Which app's mouse controls the 3D view follows, and two options that apply to all of them.
struct NavigationSettingsView: View {
    @ObservedObject private var settings = NavigationSettings.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Navigation").interfaceFont(20, weight: .semibold)
                SettingsSection(title: "Options") {
                    option("Rotate around cursor", isOn: $settings.rotateAroundCursor)
                    option("Invert scroll zoom", isOn: $settings.invertScrollZoom)
                }
                SettingsSection(title: "Mouse controls") {
                    VStack(spacing: 2) {
                        ForEach(NavigationPreset.allCases) { preset in row(preset) }
                    }
                    .padding(.horizontal, -8)
                }
            }
            .padding(24)
        }
        .interfaceFont(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AppTheme.background)
    }

    private func option(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Toggle(title, isOn: isOn).labelsHidden().toggleStyle(NeutralSwitchStyle()).controlSize(.mini)
        }
    }

    private func row(_ preset: NavigationPreset) -> some View {
        let chosen = settings.preset == preset
        return Button { settings.preset = preset } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(preset.title).interfaceFont(13, weight: chosen ? .medium : nil)
                        if preset == .default { Text("Default").interfaceFont(11).foregroundStyle(AppTheme.secondaryLabel) }
                    }
                    Text(preset.summary).interfaceFont(11).foregroundStyle(AppTheme.secondaryLabel)
                }
                Spacer()
                if chosen { Image(systemName: "checkmark").interfaceFont(12, weight: .medium) }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(SurfaceButtonStyle(background: chosen ? AppTheme.controlBackground : .clear, cornerRadius: 9))
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

struct AppearanceSettingsView: View {
    @ObservedObject var settings: AppearanceSettings
    // TEMP: Light mode tuning ("" / -1 = built in).
    @AppStorage("test.light.part") private var lightPart = ""
    @AppStorage("test.light.selected") private var lightSelected = ""
    @AppStorage("test.light.exposure") private var lightExposure = -1.0
    @AppStorage("test.light.fill") private var lightFill = -1.0
    @AppStorage("test.light.shine") private var lightShine = -1.0
    @AppStorage("test.light.width") private var lightWidth = -1.0
    @AppStorage("test.light.top") private var lightTop = ""
    @AppStorage("test.light.bottom") private var lightBottom = ""
    @AppStorage("test.light.plate") private var lightPlate = ""
    @AppStorage("test.light.grid") private var lightGrid = ""
    @AppStorage("test.light.warning") private var lightWarning = ""


    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 16) {
            Text("Appearance").interfaceFont(20, weight: .semibold)
            SettingsSection(title: "Color mode") {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(AppAppearance.allCases) { mode in
                        ColorModeChoice(mode: mode, selected: settings.mode == mode) { settings.mode = mode }
                    }
                }
            }
            SettingsSection(title: "Interface size") {
                InterfaceSizeControl(selection: $settings.interfaceSize)
            }
            // TEMP: tuning Light mode's 3D view. Only takes effect in Light mode.
            SettingsSection(title: "Test Light mode viewport") {
                HStack(spacing: 16) {
                    colorWell("Part", $lightPart, fallback: "D9D9D9")
                    colorWell("Selected part", $lightSelected, fallback: "BFD9FF")
                }
                HStack(spacing: 16) {
                    colorWell("Background top", $lightTop, fallback: "F5F5F5")
                    colorWell("Bottom", $lightBottom, fallback: "D6D6D6")
                }
                HStack(spacing: 16) {
                    colorWell("Plate", $lightPlate, fallback: "C7C7C7")
                    colorWell("Grid", $lightGrid, fallback: "969696")
                }
                colorWell("Warning", $lightWarning, fallback: "8F6200")
                lightSlider("Exposure", $lightExposure, built: 1, range: 0.5...3)
                lightSlider("Fill light", $lightFill, built: 1, range: 0...3)
                lightSlider("Shine", $lightShine, built: 2, range: 0...6)
                lightSlider("Highlight width", $lightWidth, built: 1.8, range: 1...5)
                Button("Reset") {
                    lightPart = ""; lightSelected = ""; lightExposure = -1; lightFill = -1; lightShine = -1; lightWidth = -1
                    lightTop = ""; lightBottom = ""; lightPlate = ""; lightGrid = ""; lightWarning = ""
                }
            }
        }
        .interfaceFont(12)
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .topLeading) }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AppTheme.background)
    }

    private func colorWell(_ title: String, _ hex: Binding<String>, fallback: String) -> some View {
        HStack(spacing: 6) {
            Text(title)
            ColorPicker("", selection: Binding(get: { TestColor.color(hex.wrappedValue.isEmpty ? fallback : hex.wrappedValue, .gray) },
                                               set: { hex.wrappedValue = TestColor.hex($0) }), supportsOpacity: false).labelsHidden()
            Text(hex.wrappedValue.isEmpty ? fallback : hex.wrappedValue).monospaced().foregroundStyle(.secondary)
        }
    }
    private func lightSlider(_ title: String, _ value: Binding<Double>, built: Double, range: ClosedRange<Double>) -> some View {
        HStack(spacing: 10) {
            Text(title).frame(width: 110, alignment: .leading)
            Slider(value: Binding(get: { value.wrappedValue >= 0 ? value.wrappedValue : built }, set: { value.wrappedValue = $0 }), in: range)
            Text((value.wrappedValue >= 0 ? value.wrappedValue : built).formatted(.number.precision(.fractionLength(2))))
                .monospacedDigit().frame(width: 36, alignment: .trailing)
        }
        .frame(maxWidth: 440)
    }
}

/// A selected cube on the plate in a colour mode's own colours, whichever mode is on now, with its name underneath.
private struct ColorModeChoice: View {
    let mode: AppAppearance
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    private struct Palette {
        let top, bottom, plate, grid, edge, front, selection, cubeTop, cubeLeft, cubeRight: Color
    }
    private func color(_ n: UInt32) -> Color { Color(red: Double((n>>16)&255)/255, green: Double((n>>8)&255)/255, blue: Double(n&255)/255) }
    private var palette: Palette {
        switch mode {
        case .dark: .init(top: color(0x000000), bottom: color(0x1D1D1D), plate: color(0x0F0F0F), grid: color(0x333333), edge: color(0x4D4D4D), front: color(0xB8B8B8),
                          selection: color(0xFFFFFF), cubeTop: color(0xABABAD), cubeLeft: color(0x6F6F72), cubeRight: color(0x555558))
        case .light: .init(top: color(0xF5F5F5), bottom: color(0xD6D6D6), plate: color(0xC7C7C7), grid: color(0x969696), edge: color(0x6B6B6B), front: color(0x0D0D0D),
                           selection: color(0x007AFF), cubeTop: color(0xABABAD), cubeLeft: color(0x6F6F72), cubeRight: color(0x555558))
        case .nerv: .init(top: color(0x000000), bottom: color(0x170A03), plate: color(0x080401), grid: color(0x1F9E4D), edge: color(0xFF8014), front: color(0xFFCC00),
                          selection: color(0xFFCC00), cubeTop: color(0xCBA878), cubeLeft: color(0x8A6C45), cubeRight: color(0x6D5434))
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous), colors = palette
        Button(action: action) {
            VStack(spacing: 0) {
                Canvas { context, size in
                    func at(_ u: CGFloat, _ v: CGFloat, lift: CGFloat = 0) -> CGPoint { CGPoint(x: 48 + (u - v) * 19, y: 34 + (u + v) * 9.5 - lift) }
                    func polygon(_ points: [CGPoint]) -> Path { var path = Path(); path.addLines(points); path.closeSubpath(); return path }
                    context.fill(Path(CGRect(origin: .zero, size: size)),
                                 with: .linearGradient(Gradient(colors: [colors.top, colors.bottom]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                    let plate = polygon([at(-1, -1), at(1, -1), at(1, 1), at(-1, 1)])
                    context.fill(plate, with: .color(colors.plate))
                    for step in stride(from: CGFloat(-1), through: 1, by: 0.25) {
                        var lines = Path()
                        lines.move(to: at(step, -1)); lines.addLine(to: at(step, 1))
                        lines.move(to: at(-1, step)); lines.addLine(to: at(1, step))
                        context.stroke(lines, with: .color(colors.grid), lineWidth: 0.35)
                    }
                    context.stroke(plate, with: .color(colors.edge), lineWidth: 0.7)
                    var front = Path(); front.move(to: at(-1, 1)); front.addLine(to: at(1, 1))
                    context.stroke(front, with: .color(colors.front), lineWidth: 1.1)
                    let r: CGFloat = 0.34, tall: CGFloat = 15
                    context.fill(polygon([at(-r, r), at(r, r), at(r, r, lift: tall), at(-r, r, lift: tall)]), with: .color(colors.cubeLeft))
                    context.fill(polygon([at(r, -r), at(r, r), at(r, r, lift: tall), at(r, -r, lift: tall)]), with: .color(colors.cubeRight))
                    context.fill(polygon([at(-r, -r, lift: tall), at(r, -r, lift: tall), at(r, r, lift: tall), at(-r, r, lift: tall)]), with: .color(colors.cubeTop))
                    context.stroke(polygon([at(-r, -r, lift: tall), at(r, -r, lift: tall), at(r, -r), at(r, r), at(-r, r), at(-r, r, lift: tall)]),
                                   with: .color(colors.selection), style: StrokeStyle(lineWidth: 1, lineJoin: .round))
                }
                .frame(width: 96, height: 64)
                .clipShape(shape)
                .overlay(shape.strokeBorder(selected ? AppTheme.label : hovering ? AppTheme.secondaryLabel : AppTheme.propertySeparator, lineWidth: selected ? 2 : 1))
                Text(mode.title).interfaceFont(11, weight: selected ? .medium : nil)
                    .foregroundStyle(selected ? AppTheme.label : AppTheme.secondaryLabel)
                    .padding(.top, 5)
                if mode == .dark { Text("Default").interfaceFont(10.5).foregroundStyle(AppTheme.secondaryLabel) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(mode == .dark ? "Dark, default" : mode.title)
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

/// How the 3D view responds to the mouse. Read when a drag or scroll starts, so changes apply straight away.
@MainActor
final class NavigationSettings: ObservableObject {
    static let shared = NavigationSettings()
    @Published var preset: NavigationPreset { didSet { UserDefaults.standard.set(preset.rawValue, forKey: "navigationPreset") } }
    @Published var rotateAroundCursor: Bool { didSet { UserDefaults.standard.set(rotateAroundCursor, forKey: "navigationRotateAroundCursor") } }
    @Published var invertScrollZoom: Bool { didSet { UserDefaults.standard.set(invertScrollZoom, forKey: "navigationInvertScrollZoom") } }
    private init() {
        let defaults = UserDefaults.standard
        preset = defaults.string(forKey: "navigationPreset").flatMap(NavigationPreset.init(rawValue:)) ?? .default
        rotateAroundCursor = defaults.bool(forKey: "navigationRotateAroundCursor")
        invertScrollZoom = defaults.bool(forKey: "navigationInvertScrollZoom")
    }
}
