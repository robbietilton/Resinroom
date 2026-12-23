import SwiftUI
import AppKit
import ResinroomCore

/// Lengths shown in the interface: millimetres or inches (Settings > Appearance). Everything is stored in millimetres;
/// only what's shown and typed changes. Fine process settings (layer height, support sizes) stay in millimetres.
enum InterfaceUnit: String, CaseIterable, Identifiable {
    case millimeters = "mm", inches = "in"
    var id: String { rawValue }
    static let key = "interfaceUnit"
    static var current: InterfaceUnit { InterfaceUnit(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .millimeters }
    var title: String { self == .inches ? "Inches" : "Millimeters" }
    /// Shown units per millimetre.
    var perMillimeter: Float { self == .inches ? 1 / 25.4 : 1 }
    /// A length in millimetres, shown with its unit: one decimal in millimetres, three in inches.
    func format(_ millimeters: Double) -> String {
        let shown = millimeters * Double(perMillimeter)
        return shown.formatted(.number.precision(.fractionLength(self == .inches ? 0...3 : 0...1))) + " " + rawValue
    }
}

enum AppAppearance: String, CaseIterable, Identifiable {
    case dark
    case light
    /// Dark, recoloured like the NERV screens in Evangelion: black with an amber cast, orange edges, green grid. Colours only.
    case nerv
    /// Dark, in the deep violet of a resin printer's 405 nm UV light: violet surfaces and lilac text, parts glowing
    /// like uncured resin, the layer cut bright like an exposed layer.
    case uv
    /// Light and warm, like a clay render: sand surfaces, brown text, terracotta parts and buttons, a sage selection.
    case clay

    var id: String { rawValue }
    var title: String { switch self { case .dark: "Dark"; case .light: "Light"; case .nerv: "Nerv"; case .uv: "405 nm"; case .clay: "Clay" } }
    var colorScheme: ColorScheme { self == .light || self == .clay ? .light : .dark }
    /// Nerv and 405 nm share Dark's system appearance and Clay shares Light's, so views drawn in another mode keep its greys until rebuilt:
    /// the windows are rebuilt whenever this changes.
    var rebuildKey: Self { self == .light ? .dark : self }
    /// Each mode's colour for the 3D view's selection (orange in Dark, blue in Light, yellow in NERV). It's the only
    /// colour that isn't a status: the rest of the interface is greyscale.
    var accent: SIMD4<Float> {
        switch self {
        case .dark: AppTheme.defaultAccent
        case .light: SIMD4(0.0, 0.48, 1.0, 1)
        case .nerv: SIMD4(1.0, 0.8, 0.0, 1)
        case .uv: SIMD4(0.72, 0.48, 1.0, 1)
        case .clay: SIMD4(0.5, 0.64, 0.54, 1)
        }
    }
}

enum InterfaceSize: String, CaseIterable, Identifiable {
    case small, medium, large

    var id: Self { self }
    var title: String { rawValue.capitalized }
    var extra: CGFloat { self == .small ? 0 : self == .medium ? 1.5 : 3 }
}

private struct InterfaceSizeKey: EnvironmentKey {
    static let defaultValue = InterfaceSize.small
}

private struct InterfaceAccentKey: EnvironmentKey {
    static let defaultValue = AppTheme.defaultAccent
}

extension EnvironmentValues {
    var interfaceSize: InterfaceSize {
        get { self[InterfaceSizeKey.self] }
        set { self[InterfaceSizeKey.self] = newValue }
    }

    var interfaceAccent: SIMD4<Float> {
        get { self[InterfaceAccentKey.self] }
        set { self[InterfaceAccentKey.self] = newValue }
    }
}

private struct InterfaceFont: ViewModifier {
    @Environment(\.interfaceSize) private var interfaceSize
    let size: CGFloat
    let weight: Font.Weight?

    func body(content: Content) -> some View {
        content.font(.system(size: size + interfaceSize.extra, weight: weight))
    }
}

extension View {
    /// Text and icons in the colour mode's colours. Set on content, not on a TabView: its toolbar icons
    /// would take the colour resolved for the wrong appearance and vanish in Light.
    @ViewBuilder func themedText() -> some View {
        if let text = AppTheme.modeText {
            foregroundStyle(Color(nsColor: text.0), Color(nsColor: text.1), Color(nsColor: text.2))
        } else {
            self // Dark and Light keep the system's own text styles untouched.
        }
    }
    func interfaceFont(_ size: CGFloat, weight: Font.Weight? = nil) -> some View {
        modifier(InterfaceFont(size: size, weight: weight))
    }
}

@MainActor
final class AppearanceSettings: ObservableObject {
    /// The colour mode in use. With `automatic` it's Dark or Light, following macOS.
    @Published private(set) var mode: AppAppearance {
        didSet { AppTheme.setMode(mode); apply() }
    }
    /// Follow macOS: Dark or Light as the system switches (NERV is only ever chosen by hand).
    @Published private(set) var automatic: Bool
    private var systemObservation: NSKeyValueObservation?

    /// A mode by hand, or nil for Automatic.
    func choose(_ choice: AppAppearance?) {
        automatic = choice == nil
        UserDefaults.standard.set(choice?.rawValue ?? "automatic", forKey: "appearanceMode")
        if let choice { mode = choice } else { apply(); mode = Self.systemMode }
    }
    private static var systemMode: AppAppearance {
        NSApplication.shared.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .aqua ? .light : .dark
    }

    @Published var interfaceSize: InterfaceSize {
        didSet { UserDefaults.standard.set(interfaceSize.rawValue, forKey: "interfaceSize") }
    }
    var accent: SIMD4<Float> { mode.accent }

    init() {
        let defaults = UserDefaults.standard
        interfaceSize = defaults.string(forKey: "interfaceSize").flatMap(InterfaceSize.init(rawValue:)) ?? .small
        defaults.removeObject(forKey: "interfaceAccent") // The accent now comes with the colour mode.
        let saved = UserDefaults.standard.string(forKey: "appearanceMode") ?? ""
        automatic = saved == "automatic"
        mode = AppAppearance(rawValue: saved) ?? .dark
        if automatic { NSApplication.shared.appearance = nil; mode = Self.systemMode }
        AppTheme.setMode(mode)
        apply()
        // In Automatic, macOS switching between Light and Dark switches the mode too.
        systemObservation = NSApplication.shared.observe(\.effectiveAppearance) { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self, self.automatic, self.mode != Self.systemMode else { return }
                self.mode = Self.systemMode
            }
        }
    }

    private func apply() {
        // Automatic leaves the app following the system; otherwise the chosen mode sets it.
        NSApplication.shared.appearance = automatic ? nil : NSAppearance(named: mode.colorScheme == .light ? .aqua : .darkAqua)
    }
}

/// Theme colours. The accent is only for the 3D view's selection; controls are greyscale.
enum AppTheme {
    static let defaultAccent = SIMD4<Float>(0.96, 0.24, 0.075, 1)

    static func accentColor(_ rgba: SIMD4<Float>) -> Color {
        Color(red: Double(rgba.x), green: Double(rgba.y), blue: Double(rgba.z))
    }

    static func linearAccent(_ rgba: SIMD4<Float>) -> SIMD4<Float> {
        SIMD4(Float(linearChannel(Double(rgba.x))), Float(linearChannel(Double(rgba.y))),
              Float(linearChannel(Double(rgba.z))), 1)
    }

    /// The colour mode, stored when it's chosen so drawing never has to look it up.
    private(set) static var mode = AppAppearance(rawValue: UserDefaults.standard.string(forKey: "appearanceMode") ?? "") ?? .dark
    /// The 3D view's colours (top, bottom, plate, grid, outline) in linear light, built once per mode.
    private(set) static var viewportPalette = makeViewportPalette(mode)
    /// A light background (Light and Clay).
    static var isLight: Bool { mode.colorScheme == .light }
    /// The plate's FRONT label and edge mark: a neutral a step stronger than the grid, or nil in NERV (its yellow).
    static var plateFrontLinear: SIMD4<Float>? { viewportPalette["front"] }
    static var selectionOutlineLinear: SIMD4<Float>? { viewportPalette["selection"] }
    /// Light mode lights its parts and supports brighter (1.6×) so they read like their colours on the pale backdrop,
    /// with a faint, tight highlight (shine 0.46, width 1) so the bright faces don't glare.
    /// NERV (chosen live): exposure 1.25, shine 1.15, highlight width 2.
    /// Clay: matte, a little brighter than Dark (exposure 1.35) with almost no highlight (shine 0.12), like fired clay.
    static var viewportExposure: Float { switch mode { case .light: lightLighting.exposure; case .nerv: 1.25; case .clay: 1.35; case .dark, .uv: 0 } }
    static var viewportShine: Float? { switch mode { case .light: lightLighting.shine; case .nerv: 1.15; case .clay: 0.12; case .dark, .uv: nil } }
    static var viewportHighlightWidth: Float? { switch mode { case .light, .clay: lightLighting.width; case .nerv: 2; case .dark, .uv: nil } }
    static let lightLighting = (exposure: Float(1.6), shine: Float(0.46), width: Float(1))
    /// A selected part's rim: faces turned away from the view lean toward the mode's rim colour, so its shape stands out
    /// without an outline. The colour is the palette's "selectionRim", else a deeper shade of the selection colour.
    static var selectionRim: Float { switch mode { case .dark: 1.6; case .light: 1.1; case .nerv, .uv: 1.0; case .clay: 0.7 } }
    /// The white highlight on a selected part, in every mode: a little gloss without greying the colour.
    static let selectionShine: Float = 0.6
    /// Dark draws a selected part's supports exactly as Light does: Light's colour under Light's lighting.
    static var selectedSupportsLitLikeLight: Bool { mode == .dark }
    static var selectedPartLinear: SIMD4<Float>? { viewportPalette["selectedPart"] }
    /// The drag-select box: the mode's own, else its selection colour.
    static var marqueeLinear: SIMD4<Float>? { viewportPalette["marquee"] ?? viewportPalette["selection"] }
    static var isNerv: Bool { mode == .nerv }
    static var isUV: Bool { mode == .uv }
    static var isClay: Bool { mode == .clay }
    static func setMode(_ newMode: AppAppearance) {
        mode = newMode
        viewportPalette = makeViewportPalette(newMode)
    }
    private static func makeViewportPalette(_ mode: AppAppearance) -> [String: SIMD4<Float>] {
        func linear(_ x: Float) -> Float { x <= 0.04045 ? x/12.92 : pow((x+0.055)/1.055,2.4) }
        func rgb(_ r: Float, _ g: Float, _ b: Float) -> SIMD4<Float> { SIMD4(linear(r), linear(g), linear(b), 1) }
        switch mode {
        case .light:
            func hex(_ n: Float) -> SIMD4<Float> { rgb(n/255, n/255, n/255) }
            return ["top": hex(0xEB), "bottom": hex(0xCB), "plate": hex(0xC0), "grid": hex(0xA9), "outline": rgb(0.42,0.42,0.42), "front": rgb(0.05,0.05,0.05),
                    // A selected part: a saturated blue (#3D86FF) that holds up under shading and at a distance.
                    "selectedPart": rgb(0x3D/255.0,0x86/255.0,1.0),
                    // A selected part's supports: a deeper, saturated blue (#2954C2), set against the part as Dark's are.
                    "selectedSupports": rgb(0x29/255.0,0x54/255.0,0xC2/255.0),
                    // Cut faces: a bright cyan (#00DEFF) where the view is cut at a layer, a deeper one (#009DDD) in X-ray.
                    "cut": rgb(0x00/255.0,0xDE/255.0,1.0), "xrayCut": rgb(0x00/255.0,0x9D/255.0,0xDD/255.0),
                    // Parts: a mid-light grey (#C4C4C4): light on the pale plate, but a step below white so the blue reads.
                    "part": rgb(0xC4/255.0,0xC4/255.0,0xC4/255.0)]
        case .nerv:
            // NERV screens: black sky with a faint amber floor, near-black plate, green grid, orange plate edge.
            return ["top": rgb(0,0,0), "bottom": rgb(0.09,0.04,0.01), "plate": rgb(0.03,0.015,0.005),
                    "grid": rgb(0.12,0.62,0.3), "outline": rgb(1.0,0.5,0.08),
                    // Selected: Eva-01 against the orange parts: a purple part (#8632EC), its supports and base a deep purple
                    // (#400078), and a bright green cut face (#1FBD4C).
                    "selectedPart": rgb(0x86/255.0,0x32/255.0,0xEC/255.0),
                    "cut": rgb(0x1F/255.0, 0xBD/255.0, 0x4C/255.0),
                    "selectedSupports": rgb(0x40/255.0, 0x00/255.0, 0x78/255.0),
                    // Its rim lightens to a pale violet (#C8A3F6).
                    "selectionRim": rgb(0xC8/255.0, 0xA3/255.0, 0xF6/255.0),
                    // The X-ray cut face: a yellow-green (#B3C700).
                    "xrayCut": rgb(0xB3/255.0, 0xC7/255.0, 0x00/255.0)]
        case .uv:
            // A violet-black sky over a deep violet floor, a violet grid. Parts are violet and glow at their edges (the
            // shader's 405 nm glow); a selected part is pale lilac; the layer cut is near-white, like an exposed layer.
            func hex(_ n: UInt32) -> SIMD4<Float> { rgb(Float((n>>16)&255)/255, Float((n>>8)&255)/255, Float(n&255)/255) }
            return ["top": hex(0x06010F), "bottom": hex(0x1C0740), "plate": hex(0x12052A), "grid": hex(0x4A23A8), "outline": hex(0x7A4CF0),
                    "front": hex(0xC9A8FF), "part": hex(0x6A34D0), "selectedPart": hex(0xE2CCFF), "selectedSupports": hex(0xA57CF0),
                    "selectionRim": hex(0x7A3FFF), "cut": hex(0xF4EAFF), "xrayCut": hex(0xB98CFF), "marquee": hex(0xC9A8FF)]
        case .clay:
            // Warm sand sky and plate, a soft tan grid, terracotta parts (#C8734F); a selected part is sage (#7FA38A), its
            // supports a deeper sage; cut faces are cream, light against the terracotta.
            func hex(_ n: UInt32) -> SIMD4<Float> { rgb(Float((n>>16)&255)/255, Float((n>>8)&255)/255, Float(n&255)/255) }
            return ["top": hex(0xF1E4D2), "bottom": hex(0xE2CFB6), "plate": hex(0xE8D6BE), "grid": hex(0xD2BC9C), "outline": hex(0xA07A60),
                    "front": hex(0x5A3424), "part": hex(0xC8734F), "selectedPart": hex(0x7FA38A), "selectedSupports": hex(0x5E8A6C),
                    "selectionRim": hex(0x3F6B50), "cut": hex(0xFFF3E0), "xrayCut": hex(0x6E9A7E)]
        case .dark:
            // Keep the previously chosen background gradient when retiring the palette UI.
            let saved = UserDefaults.standard.dictionary(forKey:"viewportColors") as? [String:String]
            func hex(_ key: String, _ fallback: String) -> SIMD4<Float> {
                let n = UInt32(saved?[key] ?? fallback, radix: 16) ?? 0
                return rgb(Float((n>>16)&255)/255, Float((n>>8)&255)/255, Float(n&255)/255)
            }
            return ["top": hex("top","000000"), "bottom": hex("bottom","1D1D1D"), "plate": rgb(0.06,0.06,0.06),
                    "grid": rgb(0.2,0.2,0.2), "outline": rgb(0.3,0.3,0.3), "front": rgb(0.72,0.72,0.72),
                    // Selected: a matte blue (#6997DE) whose turned-away faces deepen to a saturated blue (#1E46A8), on darker
                    // grey parts (#8C8C8C). The drag-select box stays at 95 % white.
                    "selectedPart": rgb(0x69/255.0,0x97/255.0,0xDE/255.0),
                    // Cut faces: a light cyan (#53C5F3) where the view is cut at a layer, a deeper one (#009DDD) in X-ray.
                    "cut": rgb(0x53/255.0,0xC5/255.0,0xF3/255.0), "xrayCut": rgb(0x00/255.0,0x9D/255.0,0xDD/255.0),
                    "selectionRim": rgb(0x1E/255.0,0x46/255.0,0xA8/255.0),
                    "part": rgb(0x8C/255.0,0x8C/255.0,0x8C/255.0),
                    // A selected part's supports: a saturated blue (#2449A1), drawn with Light's lighting, matte.
                    "selectedSupports": rgb(0x24/255.0,0x49/255.0,0xA1/255.0),
                    "marquee": rgb(0.95,0.95,0.95)]
        }
    }
    static let background = surface(light: 246, dark: 0)
    static let panelHeader = surface(light: 231, dark: 26)
    static let panelBackground = surface(light: 255, dark: 21)
    static let controlBackground = surface(light: 226, dark: 38)
    static let panelInputBackground = surface(light: 237, dark: 32)
    static let panelInputHover = surface(light: 223, dark: 42)
    static let controlPressed = surface(light: 210, dark: 51)
    static let controlSelection = surface(light: 190, dark: 74)
    static let controlTint = surface(light: 92, dark: 112)
    /// The faint outline of a quiet button such as Cancel. Hovering fills it with the same grey.
    static let quietButtonOutline = surface(light: 214, dark: 47)
    /// Hovering anything that removes or ends something: Clear holes, Remove printer, Stop. Deep enough that white reads well on it.
    static let destructiveHover = Color(red: 217/255, green: 58/255, blue: 63/255)
    /// The selected row in Objects: in Light the same soft grey as hovering a menu row (#E5E5E5), in Dark a near-black.
    static let objectSelection = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? darkGrey(27) : lightGrey(223)
    })
    static let propertySeparator = surface(light: 207, dark: 30)
    /// The main action's button. The interface is greyscale; colour is kept for status and the 3D selection.
    /// In Nerv it's the theme's yellow instead.
    static let primaryFill = primary(light: 28, dark: 235, nerv: (240, 190, 0))
    static let primaryHover = primary(light: 60, dark: 255, nerv: (255, 212, 40))
    static let primaryPressed = primary(light: 10, dark: 204, nerv: (205, 160, 0))
    private static func primary(light: CGFloat, dark: CGFloat, nerv: (CGFloat, CGFloat, CGFloat)) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua, isNerv {
                return NSColor(srgbRed: nerv.0 / 255, green: nerv.1 / 255, blue: nerv.2 / 255, alpha: 1)
            }
            if appearance.bestMatch(from: [.darkAqua, .aqua]) == .aqua, isClay {
                // Clay: terracotta (#C2643E), lighter when hovered, deeper when pressed.
                let k = (light - 28) / 100
                let base: (CGFloat, CGFloat, CGFloat) = (0xC2, 0x64, 0x3E)
                func step(_ c: CGFloat) -> CGFloat { (k > 0 ? c + (255 - c) * k * 0.5 : c * (1 + k)) / 255 }
                return NSColor(srgbRed: step(base.0), green: step(base.1), blue: step(base.2), alpha: 1)
            }
            return appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? darkGrey(dark) : lightGrey(light)
        })
    }
    /// A dialog's second choice, like Send Anyway. Grey, or dark amber in Nerv so it stays in the theme's warm range.
    static var secondaryActionFill: Color { isNerv ? Color(red: 66/255, green: 36/255, blue: 8/255) : controlPressed }
    static var secondaryActionHover: Color { isNerv ? Color(red: 92/255, green: 52/255, blue: 12/255) : controlSelection }
    static let primaryLabel = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .black : .white
    })
    /// A sidebar edge under the pointer: just a step more visible than its resting separator.
    /// Status: needs a look. System yellow on dark surfaces; a deeper amber in Light, where yellow washes out.
    static let warningNS = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .systemYellow
            : NSColor(srgbRed: 1, green: 0x9A / 255, blue: 0, alpha: 1) // #FF9A00: visible on the selected row and as a dot.
    }
    static let warning = Color(nsColor: warningNS)
    static let subtleSurface = Color.primary.opacity(0.08)
    static let pressedOverlay = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor.white.withAlphaComponent(0.24)
            : NSColor.black.withAlphaComponent(0.12)
    })
    static let textColor = NSColor(name: nil) { appearance in
        guard appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua else { return isClay ? clayText : NSColor(calibratedWhite: 0.12, alpha: 1) }
        return modeText?.0 ?? .white
    }
    static let secondaryTextColor = NSColor(name: nil) { appearance in
        modeText?.1 ?? .secondaryLabelColor
    }
    /// NERV-screen orange for NERV's text and icons, with a dimmer one for supporting text.
    static let nervText = NSColor(srgbRed: 1, green: 0.6, blue: 0.18, alpha: 1)
    static let nervSecondaryText = NSColor(srgbRed: 0.8, green: 0.45, blue: 0.13, alpha: 1)
    static let nervTertiaryText = NSColor(srgbRed: 0.55, green: 0.3, blue: 0.09, alpha: 1)
    /// 405 nm's lilac text, with dimmer violets for supporting text.
    static let uvText = NSColor(srgbRed: 0xC9/255, green: 0xA8/255, blue: 0xFF/255, alpha: 1)
    static let uvSecondaryText = NSColor(srgbRed: 0x8E/255, green: 0x6B/255, blue: 0xC8/255, alpha: 1)
    static let uvTertiaryText = NSColor(srgbRed: 0x5E/255, green: 0x45/255, blue: 0x90/255, alpha: 1)
    /// Clay's warm brown text, with lighter browns for supporting text.
    static let clayText = NSColor(srgbRed: 0x4E/255, green: 0x2E/255, blue: 0x20/255, alpha: 1)
    static let claySecondaryText = NSColor(srgbRed: 0x8A/255, green: 0x64/255, blue: 0x50/255, alpha: 1)
    static let clayTertiaryText = NSColor(srgbRed: 0xB0/255, green: 0x90/255, blue: 0x78/255, alpha: 1)
    /// The mode's own primary, secondary and tertiary text colours, or nil where the system's are used.
    static var modeText: (NSColor, NSColor, NSColor)? {
        switch mode {
        case .nerv: (nervText, nervSecondaryText, nervTertiaryText)
        case .uv: (uvText, uvSecondaryText, uvTertiaryText)
        case .clay: (clayText, claySecondaryText, clayTertiaryText)
        case .dark, .light: nil
        }
    }
    /// Text and icon colours that follow the colour mode: exactly SwiftUI's own `.primary`, `.secondary` and
    /// `.tertiary` in Dark and Light, NERV orange in NERV. Read when a view is built; views are rebuilt when
    /// switching into or out of NERV, so a computed value is enough.
    static var label: Color { modeText.map { Color(nsColor: $0.0) } ?? .primary }
    static var secondaryLabel: Color { modeText.map { Color(nsColor: $0.1) } ?? .secondary }
    /// For AppKit text fields: the system label colour, or the mode's own.
    static var fieldTextColor: NSColor { modeText?.0 ?? .labelColor }

    private static func surface(light: CGFloat, dark: CGFloat) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? darkGrey(dark) : lightGrey(light)
        })
    }
    /// A Dark grey (0–255), or in 405 nm the same step as a violet: near-black #06040F up to #9166FF for the brightest fills.
    static func darkGrey(_ value: CGFloat) -> NSColor {
        guard isUV else { return NSColor(calibratedWhite: value / 255, alpha: 1) }
        let v = (8 + value * 0.85) / 255
        return NSColor(srgbRed: v * 0.7, green: v * 0.5, blue: min(1, v * 1.25 + 0.02), alpha: 1)
    }
    /// A Light grey (0–255), or in Clay the same step as warm sand: white panels become #FDECD5, the window #F4E3CD.
    static func lightGrey(_ value: CGFloat) -> NSColor {
        guard isClay else { return NSColor(calibratedWhite: value / 255, alpha: 1) }
        return NSColor(srgbRed: min(255, value * 0.985 + 2) / 255, green: value * 0.925 / 255, blue: value * 0.835 / 255, alpha: 1)
    }
    // Metal's sRGB render target encodes linear shader/clear values back to display RGB.
    static let viewportBackgroundLinear = linearChannel(29.0/255) // Gradient bottom #1D1D1D; top is black.
    static let plateBackgroundLinear = Float(linearChannel(29.0/255)) // #1D1D1D
    static func linearChannel(_ value: Double) -> Double {
        value <= 0.04045 ? value/12.92 : pow((value+0.055)/1.055, 2.4)
    }
}

/// Shared hover/press feedback without changing a control's sizing.
private struct ButtonSurface: ViewModifier {
    let background: Color
    let cornerRadius: CGFloat
    var selected = false
    var primary = false
    var pressed = false
    var hoverBackground: Color = AppTheme.controlPressed
    /// Menu lists: the chosen row and a hovered row get the same soft shade.
    var quietSelection = false
    /// A button whose "selected" means its popover is open: hovering it then adds no second highlight.
    var steadySelection = false
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false
    private var fill: Color {
        // Menu lists: the chosen row and the hovered row share one soft shade (only one shows at a time).
        if quietSelection, !primary {
            if !enabled { return selected ? AppTheme.panelInputHover : background }
            return pressed ? AppTheme.controlPressed : (selected || hovered ? AppTheme.panelInputHover : background)
        }
        if selected, steadySelection, !primary { return enabled && pressed ? AppTheme.controlSelection : AppTheme.controlPressed }
        if selected {
            if primary { return enabled && pressed ? AppTheme.primaryPressed : (enabled && hovered ? AppTheme.primaryHover : AppTheme.primaryFill) }
            return enabled && (pressed || hovered) ? AppTheme.controlSelection : AppTheme.controlPressed
        }
        if !enabled { return background }
        return pressed ? AppTheme.pressedOverlay : (hovered ? hoverBackground : background)
    }
    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(fill)
            }
            .contentShape(RoundedRectangle(cornerRadius:cornerRadius,style:.continuous))
            .onHover { hovered = $0 }
    }
}
struct SurfaceButtonStyle: ButtonStyle {
    var background: Color = .clear
    var cornerRadius: CGFloat = 7
    var selected = false
    var hoverBackground: Color = AppTheme.controlPressed
    /// The main action: greyscale, light on Dark and dark on Light, so colour stays free to mean status.
    var primary = false
    /// Menu lists: a soft fill for the chosen row instead of the strong one (see `ButtonSurface`).
    var quietSelection = false
    /// Selected means "its popover is open": no extra highlight on hover (see `ButtonSurface`).
    var steadySelection = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(selected && primary ? AppTheme.primaryLabel : AppTheme.label)
            .modifier(ButtonSurface(background: background, cornerRadius: cornerRadius,
                                    selected: selected, primary: primary,
                                    pressed: configuration.isPressed, hoverBackground: hoverBackground, quietSelection: quietSelection,
                                    steadySelection: steadySelection))
    }
}
struct NeutralButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.interfaceSize) private var interfaceSize
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary)
            .padding(.horizontal,10 + interfaceSize.extra).padding(.vertical,5 + interfaceSize.extra / 2)
            .modifier(ButtonSurface(background:AppTheme.controlBackground,cornerRadius:7,pressed:configuration.isPressed))
            .opacity(isEnabled ? 1 : 0.4)
    }
}

/// A neutral switch with a consistent thumb and compact sizing.
struct NeutralSwitchStyle: ToggleStyle {
    @Environment(\.controlSize) private var controlSize
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let width: CGFloat = controlSize == .mini ? 32 : 42
        let height: CGFloat = controlSize == .mini ? 18 : 24
        Button {
            configuration.isOn.toggle()
        } label: {
            // On: the strongest fill the panel has, with a knob in the panel's own colour. Off: a quiet track and a faded knob.
            Capsule()
                .fill(configuration.isOn ? AppTheme.primaryFill : AppTheme.controlBackground)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle()
                        .fill(configuration.isOn ? AppTheme.panelBackground : AppTheme.label.opacity(0.4))
                        .frame(width: height - 6, height: height - 6)
                        .padding(3)
                }
                .frame(width: width, height: height)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.4)
        .animation(.easeInOut(duration: 0.12), value: configuration.isOn)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(.switch)
        }
    }
}

/// Rows that belong to a tool that's switched off fade well back, so they don't look like something you can use.
struct DimWhenDisabled: ViewModifier {
    /// How far an unavailable row fades. Everything that can't be used uses this one amount.
    static let faded = 0.25
    @Environment(\.isEnabled) private var isEnabled
    func body(content: Content) -> some View { content.opacity(isEnabled ? 1 : Self.faded) }
}

struct DropdownOption: Equatable {
    let value: String
    let title: String
    init(_ value: String, _ title: String? = nil) { self.value = value; self.title = title ?? value }
}

/// Keep the previous native popup appearance/behavior; only draw its arrow at the trailing edge.
struct NeutralDropdown: View {
    @Binding var selection: String
    let options: [DropdownOption]
    let label: String
    var fontSize: CGFloat = NSFont.systemFontSize
    var singleChevron = false

    var body: some View {
        NativeDropdown(selection: $selection, options: options, label: label,
                       fontSize: fontSize, singleChevron: singleChevron)
            .frame(height: 18).frame(maxWidth: .infinity)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .modifier(PanelInputSurface())
    }
}

/// Quiet input fill with restrained pointer and keyboard-focus feedback.
struct PanelInputSurface: ViewModifier {
    var focused = false
    var backgroundOpacity = 1.0
    @State private var hovered = false
    @Environment(\.isEnabled) private var enabled
    func body(content: Content) -> some View {
        content
            .background((enabled && hovered ? AppTheme.panelInputHover : AppTheme.panelInputBackground).opacity(backgroundOpacity),
                        in: RoundedRectangle(cornerRadius:7,style:.continuous))
            .overlay {
                RoundedRectangle(cornerRadius:7,style:.continuous)
                    .strokeBorder(enabled && focused ? AppTheme.controlTint : Color.clear,lineWidth:1)
                    .allowsHitTesting(false)
            }
            .onHover { hovered = $0 }
    }
}

private struct NativeDropdown: NSViewRepresentable {
    @Binding var selection: String
    let options: [DropdownOption]
    let label: String
    let fontSize: CGFloat
    let singleChevron: Bool
    @Environment(\.isEnabled) private var isEnabled
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        let cell = TrailingArrowCell(textCell: "", pullsDown: false)
        cell.singleChevron = singleChevron
        cell.arrowPosition = .noArrow
        cell.alignment = .left
        cell.lineBreakMode = .byTruncatingTail
        cell.usesSingleLineMode = true
        button.cell = cell
        button.isBordered = false
        button.font = .systemFont(ofSize: fontSize)
        button.contentTintColor = AppTheme.textColor
        button.setContentHuggingPriority(.defaultLow, for: .horizontal)
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        button.target = context.coordinator; button.action = #selector(Coordinator.choose(_:))
        return button
    }
    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.lastOptions != options {
            let menu = NSMenu()
            menu.autoenablesItems = false
            for (index, option) in options.enumerated() {
                let item = NSMenuItem(title: option.title, action: nil, keyEquivalent: "")
                item.tag = index; menu.addItem(item)
            }
            button.menu = menu
            context.coordinator.lastOptions = options
        }
        button.selectItem(at: options.firstIndex { $0.value == selection } ?? 0)
        button.font = .systemFont(ofSize:fontSize)
        button.isEnabled = isEnabled
        button.setAccessibilityLabel(label)
        button.attributedTitle = NSAttributedString(string: button.title, attributes: [
            .font: NSFont.systemFont(ofSize: fontSize),
            .foregroundColor: isEnabled ? AppTheme.textColor : NSColor.disabledControlTextColor
        ])
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSPopUpButton, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? nsView.fittingSize.width, height: 18)
    }
    final class Coordinator: NSObject {
        var parent: NativeDropdown
        var lastOptions: [DropdownOption] = []
        init(_ parent: NativeDropdown) { self.parent = parent }
        @objc func choose(_ sender: NSPopUpButton) {
            let index = sender.indexOfSelectedItem
            guard parent.options.indices.contains(index) else { return }
            parent.selection = parent.options[index].value
        }
    }
    private final class TrailingArrowCell: NSPopUpButtonCell {
        var singleChevron = false
        override func titleRect(forBounds rect: NSRect) -> NSRect {
            var title = super.titleRect(forBounds: rect)
            title.size.width = max(0, rect.maxX-14-title.minX)
            return title
        }
        override func draw(withFrame rect: NSRect, in controlView: NSView) {
            super.draw(withFrame: rect, in: controlView)
            let color: NSColor = isEnabled ? .secondaryLabelColor : .disabledControlTextColor
            let symbol = singleChevron ? "chevron.down" : "chevron.up.chevron.down"
            let height: CGFloat = singleChevron ? 6 : 12
            let arrow = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [color]))
            arrow?.draw(in: NSRect(x: rect.maxX - 10, y: rect.midY - height / 2, width: 9, height: height),
                        from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }
}

@main
struct ResinroomApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var updates = Updates.shared
    @StateObject private var appearance = AppearanceSettings()
    @StateObject private var workspace = Workspace()
    @StateObject private var printers = PrinterStore(link: PrinterLink())
    @AppStorage(ViewportPreferences.issueMarksKey) private var showIssueMarks = true
    /// The printer's build volume outline in the 3D view: off by default, remembered.
    @AppStorage(ViewportPreferences.buildVolumeKey) private var showBuildVolume = false
    @AppStorage(ViewportPreferences.transformValuesKey) private var showTransformValues = true
    @StateObject private var preview = PrintPreview()
    var body: some Scene {
        Window("Resinroom", id: "workspace") {
            WorkspaceView(workspace: workspace, printers: printers, preview: preview)
                .ignoresSafeArea(.container, edges: .top)
                .onAppear {
                    delegate.workspace = workspace; delegate.printers = printers
                    printers.resume(); workspace.usePrinter(printers.selected?.model)
                    if !delegate.hasPendingOpenRequests { workspace.offerRecovery() }
                }
                .onChange(of: printers.selected?.model) { _, model in workspace.usePrinter(model) }
                // Quitting lets go of the printer cleanly, so another app (or Anycubic's) can use it straight away.
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    printers.link.disconnect()
                }
                .frame(minWidth: 1050, minHeight: 680)
                .preferredColorScheme(appearance.mode.colorScheme)
                .id(appearance.mode.rebuildKey)
                .themedText()
                .environment(\.interfaceSize, appearance.interfaceSize)
                .environment(\.interfaceAccent, appearance.accent)
                .font(appearance.interfaceSize == .small ? nil : .system(size: 13 + appearance.interfaceSize.extra))
                .tint(AppTheme.controlTint)
                .accentColor(AppTheme.controlTint)
                .buttonStyle(NeutralButtonStyle())
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1400, height: 900)
        .commands { PrintPreviewCommands(preview: preview, workspace: workspace) }
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { updates.check() }.disabled(updates.checking)
            }
            CommandGroup(replacing: .systemServices) {}
            CommandGroup(replacing: .newItem) {
                Button("New Project", action: workspace.newProject).configuredShortcut(.newProject)
                Button("Open Project…", action: workspace.openProject).configuredShortcut(.openProject)
                Menu("Open Recent") {
                    ForEach(workspace.recentProjects, id: \.self) { url in
                        Button(url.deletingPathExtension().lastPathComponent) { workspace.openProject(url: url) }
                    }
                    Divider()
                    Button("Clear Menu", action: workspace.clearRecentProjects).disabled(workspace.recentProjects.isEmpty)
                }
                Button("Import Model…", action: workspace.chooseImport).configuredShortcut(.importModel)
            }
            CommandGroup(replacing: .saveItem) {
                CloseWindowButton()
                Button("Save Project") { workspace.save() }.configuredShortcut(.saveProject)
                Button("Save Project As…") { workspace.save(asNew: true) }.configuredShortcut(.saveAs)
                Divider()
                // Opens a print file read-only to look through its layers.
                Button("Import Print File…") { if preview.choose() { workspace.showExternalPrint = true } }
                    .configuredShortcut(.openPrint)
                Button("Export Print File…", action: workspace.requestExport).configuredShortcut(.exportPrint)
                    .disabled(workspace.visibleObjects.isEmpty || workspace.busyMessage != nil)
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Undo", action: workspace.undo).configuredShortcut(.undo).disabled(!workspace.canUndo || workspace.busyMessage != nil)
                Button("Redo", action: workspace.redo).configuredShortcut(.redo).disabled(!workspace.canRedo || workspace.busyMessage != nil)
            }
            CommandGroup(after: .pasteboard) {
                Button("Delete Selected",action:workspace.deleteFromKeyboard).configuredShortcut(.deleteSelection)
                    .disabled((workspace.selection.isEmpty && workspace.selectedFolders.isEmpty) || workspace.busyMessage != nil)
                Button("Duplicate Selected",action: workspace.duplicateFromKeyboard).configuredShortcut(.duplicate)
                    .disabled(workspace.selection.isEmpty || workspace.busyMessage != nil)
                Button("New Folder",action: workspace.newFolder).configuredShortcut(.newFolder)
                    .disabled(!workspace.canMakeFolder || workspace.busyMessage != nil)
                Divider()
                Button(ShortcutAction.resetPosition.menuTitle) { workspace.resetTransform(TransformReset.Component.move) }.configuredShortcut(.resetPosition)
                    .disabled(!workspace.canReset(.move))
                Button(ShortcutAction.resetRotation.menuTitle) { workspace.resetTransform(TransformReset.Component.rotate) }.configuredShortcut(.resetRotation)
                    .disabled(!workspace.canReset(.rotate))
                Button(ShortcutAction.resetScale.menuTitle) { workspace.resetTransform(TransformReset.Component.scale) }.configuredShortcut(.resetScale)
                    .disabled(!workspace.canReset(.scale))
            }
            CommandMenu("Viewport") {
                // Camera angles, then how the view is shown.
                Button("Home") { workspace.cameraCommand = .init(action: .home) }
                Button("Front") { workspace.cameraCommand = .init(action: .front) }.configuredShortcut(.cameraFront)
                Button("Right") { workspace.cameraCommand = .init(action: .right) }.configuredShortcut(.cameraRight)
                Button("Top") { workspace.cameraCommand = .init(action: .top) }.configuredShortcut(.cameraTop)
                Divider()
                Button("Frame Selected", action: workspace.frameSelection).configuredShortcut(.frame)
                Button("Perspective / Orthographic") { workspace.cameraCommand = .init(action: .toggleProjection) }.configuredShortcut(.projection)
                Toggle("X-Ray", isOn: Binding(get: { workspace.xrayEnabled }, set: { workspace.xrayEnabled = $0 })).configuredShortcut(.xray)
                Toggle("Local Gizmo Axes", isOn: Binding(get: { workspace.gizmoLocal }, set: { workspace.gizmoLocal = $0 }))
                    .configuredShortcut(.gizmoAxes)
                Toggle("Show Warning and Error Dots", isOn: $showIssueMarks)
                Toggle("Show Build Volume", isOn: $showBuildVolume)
                Toggle("Show Transform Values", isOn: $showTransformValues)
            }
        }
        Window("Printer camera", id: CameraWindowState.id) {
            PrinterCameraWindow(store: printers, model: printers.status)
                .closesWithCommandW()
                .preferredColorScheme(appearance.mode.colorScheme).tint(AppTheme.controlTint)
                .environment(\.interfaceSize, appearance.interfaceSize)
        }
        .defaultSize(width: 720, height: 440)
        Settings {
            SettingsRootView(printers: printers, appearance: appearance)
                .frame(width:760,height:560)
                .closesWithCommandW()
                .preferredColorScheme(appearance.mode.colorScheme).id(appearance.mode.rebuildKey).tint(AppTheme.controlTint)
                .environment(\.interfaceSize, appearance.interfaceSize)
                .buttonStyle(NeutralButtonStyle())
        }
    }
}

/// Settings with our own tab row. The native toolbar always draws its selection in the system accent;
/// this one stays greyscale like the rest of the interface, and otherwise looks the same: icon over label, rounded backing.
struct SettingsRootView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case printers = "Printers", navigation = "Navigation", keyboard = "Shortcuts", appearance = "Appearance", updates = "Updates"
        var id: Self { self }
    }
    @ObservedObject var printers: PrinterStore
    @ObservedObject var appearance: AppearanceSettings
    @AppStorage("settingsTab") private var tab: Tab = .printers
    /// Opens Settings on the Printers tab, whichever tab was last open.
    @MainActor static func showPrinters(_ openSettings: OpenSettingsAction) {
        UserDefaults.standard.set(Tab.printers.rawValue, forKey: "settingsTab")
        openSettings()
    }
    @State private var hovered: Tab?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(Tab.allCases) { item in tabButton(item) }
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            Divider()
            Group {
                switch tab {
                case .printers: PrinterSettingsView(store: printers, printer: printers.link)
                case .navigation: NavigationSettingsView()
                case .keyboard: KeyboardSettingsView()
                case .appearance: AppearanceSettingsView(settings: appearance)
                case .updates: UpdatesSettingsView()
                }
            }
            .themedText()
            .buttonStyle(NeutralButtonStyle())
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(AppTheme.background)
        .navigationTitle("Settings")
    }

    private func tabButton(_ item: Tab) -> some View {
        let selected = tab == item
        return Button { tab = item } label: {
            VStack(spacing: 3) {
                icon(item).frame(width: 28, height: 26)
                Text(item.rawValue).font(.system(size: 13))
            }
            .foregroundStyle(selected ? AppTheme.label : AppTheme.secondaryLabel)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Color.primary.opacity(selected ? 0.1 : hovered == item ? 0.05 : 0),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 ? item : (hovered == item ? nil : hovered) }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private func icon(_ item: Tab) -> some View {
        switch item {
        case .printers: Image(nsImage: .resinPrinter(size: 26)).renderingMode(.template)
        case .navigation: Image(systemName: "computermouse").font(.system(size: 20))
        case .keyboard: Image(systemName: "keyboard").font(.system(size: 20))
        case .appearance: Image(systemName: "circle.lefthalf.filled").font(.system(size: 20))
        case .updates: Image(systemName: "arrow.down.circle").font(.system(size: 20))
        }
    }
}

/// Keep the empty areas of the custom header draggable with native window behavior.
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        // SwiftUI brings the window forward again for each file opened from the Dock or Finder; without this the
        // window plays its open animation every time, as if it closed and came back.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.animationBehavior = .none
        }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var printers: PrinterStore?
    weak var workspace: Workspace? {
        didSet {
            if workspace != nil, !pendingOpenURLs.isEmpty {
                let urls = pendingOpenURLs; pendingOpenURLs.removeAll()
                queueOpen(urls)
            }
        }
    }
    private var pendingOpenURLs: [URL] = []
    private var queuedOpenDeliveries = 0
    var hasPendingOpenRequests: Bool { queuedOpenDeliveries > 0 || !pendingOpenURLs.isEmpty }
    private func queueOpen(_ urls: [URL]) {
        queuedOpenDeliveries += 1
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            defer { self.queuedOpenDeliveries -= 1 }
            if let workspace = self.workspace { workspace.openFiles(urls) }
            else { self.pendingOpenURLs.append(contentsOf: urls) }
        }
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        NSApp.activate(ignoringOtherApps: true)
        // Return from the OS open event before presenting sheets or publishing a new scene.
        queueOpen(urls)
    }
    func application(_ application: NSApplication, openFiles filenames: [String]) {
        self.application(application,open: filenames.map { URL(fileURLWithPath: $0) })
        application.reply(toOpenOrPrint: .success)
    }
    /// Posted by `Scripts/quit.swift --discard` so a rebuild can relaunch without prompts (the user's standing preference).
    static let discardAndQuit = Notification.Name("com.robbietilton.Resinroom.discardAndQuit")
    private var discarding = false

    func applicationWillFinishLaunching(_ notification: Notification) { EditMenuCleanup.start() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Apply the bundled artwork directly; development builds can retain a stale Dock icon.
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let icon = NSImage(contentsOf: url) {
            NSApp.applicationIconImage = icon
        }
        // Make the Import and Open dialogs once the window is up, so the first click opens them straight away.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            Updates.shared.start()
            if NSApp.modalWindow == nil { OpenPanels.warmUp() }
        }
        DistributedNotificationCenter.default().addObserver(forName: Self.discardAndQuit, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                self.discarding = true
                if NSApp.modalWindow != nil { NSApp.abortModal() } // Close any open dialog first.
                DispatchQueue.main.async { NSApp.terminate(nil) }
            }
        }
    }

    private func finishTerminating() -> NSApplication.TerminateReply {
        guard let link = printers?.link, link.hasActiveConnection else { return .terminateNow }
        link.disconnectAndFlush { NSApp.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if discarding { workspace?.cancelJob(); workspace?.clearRecovery(); return finishTerminating() }
        if workspace?.busyMessage != nil {
            let alert = NSAlert(); alert.messageText = "An operation is still running"
            alert.informativeText = "Wait for it to finish, or cancel the import before quitting."
            alert.runModal(); return .terminateCancel
        }
        guard let workspace else { return finishTerminating() }
        switch workspace.askToSaveBeforeQuitting() {
        case .cancel: return .terminateCancel
        case .discard:
            if workspace.isSaving {
                Task { @MainActor in
                    await workspace.waitForSave()
                    workspace.clearRecovery()
                    if let link = self.printers?.link, link.hasActiveConnection {
                        link.disconnectAndFlush { NSApp.reply(toApplicationShouldTerminate: true) }
                    } else {
                        NSApp.reply(toApplicationShouldTerminate: true)
                    }
                }
                return .terminateLater
            }
            workspace.clearRecovery() // Deliberately discarded: nothing to recover next launch.
            return finishTerminating()
        case .save:
            Task { @MainActor in
                let saved = await workspace.saveAndWait()
                if saved { workspace.clearRecovery() }
                if saved, let link = self.printers?.link, link.hasActiveConnection {
                    link.disconnectAndFlush { NSApp.reply(toApplicationShouldTerminate: true) }
                } else {
                    NSApp.reply(toApplicationShouldTerminate: saved)
                }
            }
            return .terminateLater
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// A resin printer: a tinted hood over a short base, with the build plate and vat inside.
/// Drawn on a 24-unit grid like the system symbols, as a template so it takes the surrounding colour.
extension NSImage {
    static func resinPrinter(size: CGFloat, lineWidth: CGFloat = 1.1) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
            let unit = size / 24
            func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
                NSRect(x: x * unit, y: y * unit, width: w * unit, height: h * unit)
            }
            let path = NSBezierPath(roundedRect: rect(5.5, 3.5, 13, 12.5), xRadius: 2 * unit, yRadius: 2 * unit) // Hood
            path.append(NSBezierPath(roundedRect: rect(3, 16, 18, 4.5), xRadius: 1.4 * unit, yRadius: 1.4 * unit)) // Base
            for (a, b) in [((9.0, 9.5), (15.0, 9.5)), ((12.0, 6.5), (12.0, 9.5)), ((8.0, 14.0), (16.0, 14.0))] { // Plate, rod, vat
                path.move(to: NSPoint(x: a.0 * unit, y: a.1 * unit)); path.line(to: NSPoint(x: b.0 * unit, y: b.1 * unit))
            }
            path.lineWidth = lineWidth * unit; path.lineCapStyle = .round; path.lineJoinStyle = .round
            NSColor.black.setStroke(); path.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// The resin printer icon in SwiftUI, following the interface size setting.
struct ResinPrinterIcon: View {
    var size: CGFloat
    var lineWidth: CGFloat = 1.1
    @Environment(\.interfaceSize) private var interfaceSize
    var body: some View {
        Image(nsImage: .resinPrinter(size: size + interfaceSize.extra, lineWidth: lineWidth)).renderingMode(.template)
    }
}

/// A docked divider keeps sidebar resizing separate from viewport navigation.
/// A resize follows an absolute pointer in the window, never the moving divider's local space.
struct SidebarResizeDrag {
    static let railWidth: Double = 32
    static let handleWidth: Double = 5
    /// Pointer travel before a press counts as a drag rather than a click.
    static let clickSlop: Double = 3
    /// How far past the minimum an expanded panel is dragged before it collapses.
    static let collapseOvershoot: Double = 48
    /// How far out a collapsed panel is dragged before it opens.
    static let openDistance: Double = 24

    let initialWidth: Double
    let initialPointerX: Double
    let range: ClosedRange<Double>
    let trailing: Bool
    let displayScale: Double
    var startedCollapsed = false

    var restoredWidth: Double { min(range.upperBound, max(range.lowerBound, initialWidth)) }
    private func outward(at pointerX: Double) -> Double { (pointerX - initialPointerX) * (trailing ? -1 : 1) }
    func proposedWidth(at pointerX: Double) -> Double {
        (startedCollapsed ? Self.railWidth : restoredWidth) + outward(at: pointerX)
    }
    /// Whether the panel should be collapsed with the pointer here. Evaluated live, so reversing cancels it.
    func shouldCollapse(at pointerX: Double) -> Bool {
        startedCollapsed ? outward(at: pointerX) < Self.openDistance
                         : proposedWidth(at: pointerX) < range.lowerBound - Self.collapseOvershoot
    }
    func width(at pointerX: Double) -> Double {
        let value = min(range.upperBound, max(range.lowerBound, proposedWidth(at: pointerX)))
        let scale = max(1, displayScale)
        return min(range.upperBound, max(range.lowerBound, (value * scale).rounded() / scale))
    }
}

struct ViewportToolbarMetrics {
    let interfaceSize: InterfaceSize
    let padding: CGFloat = 4
    let spacing: CGFloat = 3
    let cornerRadius: CGFloat = 10
    var buttonWidth: CGFloat { 30 + 2 * interfaceSize.extra }
    var buttonHeight: CGFloat { 29 + 2 * interfaceSize.extra }
    var width: CGFloat { buttonWidth + 2 * padding }

    func height(for buttonCount: Int) -> CGFloat {
        CGFloat(buttonCount) * buttonHeight + CGFloat(max(0, buttonCount - 1)) * spacing + 2 * padding
    }
}

/// A sidebar and its edge. The edge stays the same view whether the panel is open or collapsed, so one drag can
/// collapse and reopen the panel live; swapping views would destroy the gesture in progress.
struct DockedSidebar<Content: View>: View {
    @Binding var width: Double
    @Binding var visible: Bool
    let range: ClosedRange<Double>
    /// The width a double-click on the edge returns to.
    let defaultWidth: Double
    let trailing: Bool
    let title: String
    var flushEdge = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 0) {
            if !trailing && visible { content() }
            edge.padding(trailing ? .trailing : .leading,
                         flushEdge && visible ? -SidebarResizeDrag.handleWidth : 0)
            if trailing && visible { content() }
        }
    }

    private var edge: some View {
        SidebarEdge(width: $width, visible: $visible, range: range, defaultWidth: defaultWidth, trailing: trailing,
                    title: title, flushEdge: flushEdge)
    }
}

/// Open: a thin resize divider. Collapsed: a full-height rail that opens on click or drag.
private struct SidebarEdge: View {
    @Binding var width: Double
    @Binding var visible: Bool
    let range: ClosedRange<Double>
    let defaultWidth: Double
    let trailing: Bool
    let title: String
    let flushEdge: Bool
    @Environment(\.displayScale) private var displayScale
    @GestureState private var pressed = false
    @State private var drag: SidebarResizeDrag?
    @State private var moved = false
    @State private var hovered = false
    @State private var overEdgeLine = false
    @State private var settled = false
    @State private var cursorPushed = false
    /// A pointer passing over the edge doesn't change the cursor. The line keeps its colour; only the cursor changes.
    private static let hoverDelay: Duration = .milliseconds(40)
    private var grabbing: Bool { pressed && (moved || visible) }
    private var showsResizeCursor: Bool { settled || grabbing }

    private func apply(_ change: () -> Void) {
        var transaction = Transaction(); transaction.disablesAnimations = true
        withTransaction(transaction, change)
    }

    var body: some View {
        ZStack {
            if !visible {
                AppTheme.background
                VStack(spacing: 0) {
                    Image(systemName: trailing ? "sidebar.right" : "sidebar.left")
                        .font(.system(size: 14)).foregroundStyle(hovered ? AppTheme.label : AppTheme.secondaryLabel)
                        .frame(height: 30).padding(.top, 6)
                    Spacer(minLength: 0)
                }
            }
            Rectangle()
                .fill(AppTheme.propertySeparator)
                .frame(width: 1)
                .frame(maxWidth: .infinity, alignment: visible && !flushEdge ? .center : (trailing ? .leading : .trailing))
        }
        .frame(width: visible ? SidebarResizeDrag.handleWidth : SidebarResizeDrag.railWidth)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($pressed) { _, state, transaction in
                transaction.disablesAnimations = true
                state = true
            }
            .onChanged { value in
                if drag == nil {
                    drag = SidebarResizeDrag(initialWidth: width, initialPointerX: value.startLocation.x, range: range,
                                             trailing: trailing, displayScale: displayScale, startedCollapsed: !visible)
                }
                guard let drag else { return }
                if hypot(value.translation.width, value.translation.height) >= SidebarResizeDrag.clickSlop { moved = true }
                guard moved || !drag.startedCollapsed else { return }
                let collapse = drag.shouldCollapse(at: value.location.x)
                let next = collapse ? drag.restoredWidth : drag.width(at: value.location.x)
                guard next != width || collapse == visible else { return }
                apply { width = next; visible = !collapse }
            }
            .onEnded { _ in
                if !moved {
                    if drag?.startedCollapsed ?? !visible { apply { visible = true } } // A click anywhere on the rail.
                    else if (NSApp.currentEvent?.clickCount ?? 1) >= 2 { // Double-click: back to the default width.
                        apply { width = min(range.upperBound, max(range.lowerBound, defaultWidth)) }
                    }
                }
                drag = nil; moved = false
            })
        .onContinuousHover { phase in
            switch phase {
            case .active(let location):
                hovered = true
                overEdgeLine = visible || abs(location.x - (trailing ? 0 : SidebarResizeDrag.railWidth)) <= SidebarResizeDrag.handleWidth
            case .ended:
                hovered = false; overEdgeLine = false
            }
        }
        .onChange(of: visible) { _, _ in hovered = false; overEdgeLine = false } // The pointer's position changed relative to the edge.
        .onChange(of: pressed) { _, active in
            // Also resets on cancellation, not only mouse-up. Deferred so a mouse-up's own handler sees the drag first.
            if !active { DispatchQueue.main.async { if !pressed { drag = nil; moved = false } } }
        }
        .task(id: overEdgeLine) {
            guard overEdgeLine else { settled = false; return }
            try? await Task.sleep(for: Self.hoverDelay)
            guard !Task.isCancelled else { return }
            settled = true
        }
        .onChange(of: showsResizeCursor) { _, active in
            guard active != cursorPushed else { return }
            cursorPushed = active
            if active { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
        }
        .onDisappear {
            if cursorPushed { NSCursor.pop(); cursorPushed = false }
            hovered = false; overEdgeLine = false; settled = false; drag = nil; moved = false
        }
        .help(visible ? "" : "Show " + title)
        .accessibilityElement()
        .accessibilityLabel(visible ? "Resize " + title : "Show " + title)
        .accessibilityValue(visible ? "\(Int(width)) points" : "")
        .accessibilityAddTraits(visible ? [] : .isButton)
        .accessibilityAction { if !visible { apply { visible = true } } }
        .accessibilityAction(named: visible ? "Collapse sidebar" : "Show sidebar") { apply { visible.toggle() } }
        .accessibilityAdjustableAction { direction in
            let delta: Double
            switch direction {
            case .increment: delta = 10
            case .decrement: delta = -10
            @unknown default: return
            }
            apply { width = min(range.upperBound, max(range.lowerBound, width + delta)) }
        }
    }
}

/// macOS adds Writing Tools, AutoFill, Dictation and Emoji & Symbols to any Edit menu, and adds them back when the
/// menu is rebuilt, including while the menu is opening. Dictation and Emoji are turned off before the menu exists.
/// Every item macOS adds is taken off as soon as it's added (even mid-open, in the menu-tracking run loop mode),
/// as well as after every pass of the event loop and just before a menu opens.
@MainActor
enum EditMenuCleanup {
    private static let titles: Set<String> = ["writing tools", "autofill", "start dictation…", "start dictation...", "emoji & symbols"]
    private static let actions: Set<String> = ["startDictation:", "orderFrontCharacterPalette:", "showWritingTools:"]
    private static var pending = false

    static func start() {
        UserDefaults.standard.register(defaults: ["NSDisabledDictationMenuItem": true, "NSDisabledCharacterPaletteMenuItem": true])
        for name in [NSApplication.didUpdateNotification, NSMenu.didBeginTrackingNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in
                MainActor.assumeIsolated { prune() }
            }
        }
        // Take the new item off right away, before the open menu can draw it (waiting a run-loop turn showed it for a
        // frame). Only the added item is removed here; a full tidy follows on the next turn, in menu-tracking mode too.
        NotificationCenter.default.addObserver(forName: NSMenu.didAddItemNotification, object: nil, queue: nil) { note in
            MainActor.assumeIsolated {
                guard let menu = note.object as? NSMenu, menu === editMenu,
                      let index = note.userInfo?["NSMenuItemIndex"] as? Int, menu.items.indices.contains(index) else { return }
                // A separator added at the very end is the one macOS puts before its own items; ours never end the menu.
                let item = menu.items[index]
                if unwanted(item) || (item.isSeparatorItem && index == menu.numberOfItems - 1) { menu.removeItem(at: index) }
                guard !pending else { return }
                pending = true
                RunLoop.main.perform(inModes: [.common, .eventTracking]) { MainActor.assumeIsolated { pending = false; prune() } }
            }
        }
    }

    private static func unwanted(_ item: NSMenuItem) -> Bool {
        titles.contains(item.title.lowercased()) || item.action.map { actions.contains(NSStringFromSelector($0)) } == true
    }

    private static var editMenu: NSMenu? { NSApp.mainMenu?.items.first(where: { $0.submenu?.title == "Edit" })?.submenu }

    private static func prune() {
        guard let menu = editMenu, menu.items.contains(where: unwanted) || menu.items.last?.isSeparatorItem == true else { return }
        for index in menu.items.indices.reversed() where unwanted(menu.items[index]) { menu.removeItem(at: index) }
        // Tidy separators left doubled or trailing by the removals.
        var index = menu.numberOfItems - 1
        while index >= 0 {
            let item = menu.items[index]
            if item.isSeparatorItem && (index == menu.numberOfItems - 1 || index == 0 || menu.items[index - 1].isSeparatorItem) {
                menu.removeItem(at: index)
            }
            index -= 1
        }
    }
}
