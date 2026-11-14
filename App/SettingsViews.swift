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
/// One setting: its name on the left, its control on the right.
private struct SettingsRow<Control: View>: View {
    let title: String
    @ViewBuilder let control: Control
    init(_ title: String, @ViewBuilder control: () -> Control) { self.title = title; self.control = control() }
    var body: some View {
        HStack { Text(title); Spacer(); control }.padding(.vertical, 8)
    }
}
private struct SettingsDivider: View {
    var body: some View { Divider().overlay(AppTheme.propertySeparator) }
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
                    .padding(.horizontal, -8).padding(.bottom, -8) // The last row's highlight sits as far from the bottom as from the sides.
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

    /// Each app's logo in one colour, drawn in the text colour. Blender, Rhino and Maya are Simple Icons (CC0);
    /// the rest come from Scripts/render-navigation-logos.swift.
    private static func logo(_ preset: NavigationPreset) -> String {
        switch preset {
        case .blender: "LogoBlender"; case .plasticity: "LogoPlasticity"; case .fusion: "LogoFusion"; case .solidworks: "LogoSolidWorks"
        case .rhino: "LogoRhino"; case .alias: "LogoAlias"; case .cinema4D: "LogoCinema4D"; case .maya: "LogoMaya"; case .max: "Logo3dsMax"; case .zbrush: "LogoZBrush"
        }
    }

    private func row(_ preset: NavigationPreset) -> some View {
        let chosen = settings.preset == preset
        return Button { settings.preset = preset } label: {
            HStack(spacing: 10) {
                Image(Self.logo(preset)).resizable().scaledToFit().frame(width: 16, height: 16)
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
    @AppStorage(ViewportPreferences.gridKey) private var showGrid = true
    @AppStorage(ViewportPreferences.gridSpacingKey) private var gridSpacing = 10.0
    @AppStorage(InterfaceUnit.key) private var interfaceUnit = InterfaceUnit.millimeters.rawValue


    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 16) {
            Text("Appearance").interfaceFont(20, weight: .semibold)
            SettingsSection(title: "Color mode") {
                HStack(alignment: .top, spacing: 10) {
                    ColorModeChoice(mode: nil, selected: settings.automatic) { settings.choose(nil) }
                    ForEach(AppAppearance.allCases) { mode in
                        ColorModeChoice(mode: mode, selected: !settings.automatic && settings.mode == mode) { settings.choose(mode) }
                    }
                }
            }
            SettingsSection(title: "Interface") {
                VStack(spacing: 0) {
                    SettingsRow("Size") { InterfaceSizeControl(selection: $settings.interfaceSize) }
                    SettingsDivider()
                    SettingsRow("Units") {
                        Picker("", selection: $interfaceUnit) {
                            ForEach(InterfaceUnit.allCases) { Text($0.title).tag($0.rawValue) }
                        }
                        .labelsHidden().pickerStyle(.segmented).fixedSize()
                    }
                }
                .padding(.bottom, -8)
            }
            SettingsSection(title: "Viewport") {
                VStack(spacing: 0) {
                    SettingsRow("Plate grid") {
                        Toggle("Plate grid", isOn: $showGrid).labelsHidden().toggleStyle(NeutralSwitchStyle()).controlSize(.mini)
                    }
                    SettingsDivider()
                    SettingsRow("Grid spacing") {
                        Picker("", selection: $gridSpacing) {
                            Text("5 mm").tag(5.0); Text("10 mm").tag(10.0); Text("20 mm").tag(20.0)
                        }
                        .labelsHidden().pickerStyle(.segmented).fixedSize()
                    }
                    .disabled(!showGrid).modifier(DimWhenDisabled())
                }
                // The last row's own padding would add to the card's.
                .padding(.bottom, -8)
            }
            // Debug: trying out colours. Each mode keeps its own; Reset goes back to the built-in one.
            SettingsSection(title: "Debug colors") {
                VStack(spacing: 0) {
                    DebugColorRow(title: "Slice top face", key: "cut", mode: .dark)
                    SettingsDivider()
                    DebugColorRow(title: "Slice top face", key: "cut", mode: .light)
                    SettingsDivider()
                    DebugColorRow(title: "X-ray top face", key: "xrayCut", mode: .dark)
                    SettingsDivider()
                    DebugColorRow(title: "X-ray top face", key: "xrayCut", mode: .light)
                }
                .padding(.bottom, -8)
            }
        }
        .interfaceFont(12)
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .topLeading) }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AppTheme.background)
    }
}

/// One debug colour for one mode: a colour well, its hex, and Reset when it differs from the built-in colour.
private struct DebugColorRow: View {
    let title: String, key: String, mode: AppAppearance
    @State private var hex: UInt32?
    private var shown: Color {
        if let hex { return Color(red: Double((hex>>16)&255)/255, green: Double((hex>>8)&255)/255, blue: Double(hex&255)/255) }
        let c = AppTheme.builtInColor(key, mode)
        return Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z))
    }
    var body: some View {
        SettingsRow("\(title) · \(mode == .dark ? "Dark" : "Light")") {
            HStack(spacing: 8) {
                if hex != nil {
                    Button("Reset") { hex = nil; AppTheme.setDebugColor(key, mode, nil) }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                }
                Text(hexText).monospacedDigit().foregroundStyle(.secondary)
                ColorPicker("", selection: Binding(get: { shown }, set: { color in
                    guard let c = NSColor(color).usingColorSpace(.sRGB) else { return }
                    let value = (UInt32((c.redComponent*255).rounded()) << 16) | (UInt32((c.greenComponent*255).rounded()) << 8)
                        | UInt32((c.blueComponent*255).rounded())
                    hex = value; AppTheme.setDebugColor(key, mode, value)
                }), supportsOpacity: false).labelsHidden()
            }
        }
        .onAppear { hex = AppTheme.debugColor(key, mode) }
    }
    private var hexText: String {
        if let hex { return String(format: "#%06X", hex) }
        let c = AppTheme.builtInColor(key, mode)
        return String(format: "#%02X%02X%02X", Int((c.x*255).rounded()), Int((c.y*255).rounded()), Int((c.z*255).rounded()))
    }
}

/// A part (not selected) on the plate in a colour mode's own colours, whichever mode is on now, with its name underneath.
private struct ColorModeChoice: View {
    /// nil: Automatic, drawn half Dark and half Light.
    let mode: AppAppearance?
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    private struct Palette {
        let top, bottom, plate, grid, edge, front, cubeTop, cubeLeft, cubeRight: Color
    }
    private func color(_ n: UInt32) -> Color { Color(red: Double((n>>16)&255)/255, green: Double((n>>8)&255)/255, blue: Double(n&255)/255) }
    private func palette(_ mode: AppAppearance) -> Palette {
        switch mode {
        case .dark: .init(top: color(0x000000), bottom: color(0x1D1D1D), plate: color(0x0F0F0F), grid: color(0x333333), edge: color(0x4D4D4D), front: color(0xB8B8B8),
                          cubeTop: color(0x8E8E90), cubeLeft: color(0x5C5C5F), cubeRight: color(0x464649))
        case .light: .init(top: color(0xEBEBEB), bottom: color(0xCBCBCB), plate: color(0xC0C0C0), grid: color(0xA9A9A9), edge: color(0x6B6B6B), front: color(0x0D0D0D),
                           cubeTop: color(0xC4C4C4), cubeLeft: color(0xA2A2A2), cubeRight: color(0x818181))
        case .nerv: .init(top: color(0x000000), bottom: color(0x170A03), plate: color(0x080401), grid: color(0x1F9E4D), edge: color(0xFF8014), front: color(0xFFCC00),
                          cubeTop: color(0xDD9824), cubeLeft: color(0xC76A13), cubeRight: color(0xAB4A0D))
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        Button(action: action) {
            VStack(spacing: 0) {
                Canvas { context, size in
                    if let mode { draw(context, size, palette(mode)); return }
                    // Automatic: Dark, with Light over the lower-right half.
                    draw(context, size, palette(.dark))
                    var light = context
                    var half = Path(); half.addLines([CGPoint(x: size.width, y: 0), CGPoint(x: size.width, y: size.height), CGPoint(x: 0, y: size.height)]); half.closeSubpath()
                    light.clip(to: half)
                    draw(light, size, palette(.light))
                }
                .frame(width: 96, height: 64)
                .clipShape(shape)
                .overlay(shape.strokeBorder(selected ? AppTheme.label : hovering ? AppTheme.secondaryLabel : AppTheme.propertySeparator, lineWidth: selected ? 2 : 1))
                Text(mode?.title ?? "Automatic").interfaceFont(11, weight: selected ? .medium : nil)
                    .foregroundStyle(selected ? AppTheme.label : AppTheme.secondaryLabel)
                    .padding(.top, 5)
                if mode == .dark { Text("Default").interfaceFont(10.5).foregroundStyle(AppTheme.secondaryLabel) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(mode == .dark ? "Dark, default" : mode?.title ?? "Automatic, follows macOS")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize, _ colors: Palette) {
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
    @Published var preset: NavigationPreset {
        didSet {
            UserDefaults.standard.set(preset.rawValue, forKey: "navigationPreset")
            if preset != oldValue { ShortcutSettings.shared.useFocusKey(preset.focusKey) }
        }
    }
    @Published var rotateAroundCursor: Bool { didSet { UserDefaults.standard.set(rotateAroundCursor, forKey: "navigationRotateAroundCursor") } }
    @Published var invertScrollZoom: Bool { didSet { UserDefaults.standard.set(invertScrollZoom, forKey: "navigationInvertScrollZoom") } }
    private init() {
        let defaults = UserDefaults.standard
        preset = defaults.string(forKey: "navigationPreset").flatMap(NavigationPreset.init(rawValue:)) ?? .default
        rotateAroundCursor = defaults.bool(forKey: "navigationRotateAroundCursor")
        invertScrollZoom = defaults.bool(forKey: "navigationInvertScrollZoom")
    }
}
