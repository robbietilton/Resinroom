@testable import ResinroomCore

extension SLASupports.Settings {
    /// The app always uses Lattice. These tests describe the Classic layout, which stays in the code for later.
    static func classic(preset: Preset? = nil) -> Self {
        var settings = preset.map { Self(preset: $0) } ?? Self()
        settings.structure = .classic
        return settings
    }
}
