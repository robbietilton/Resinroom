import XCTest
@testable import ResinroomCore

final class NavigationPresetsTests: XCTestCase {
    func testBlenderMatchesTheOriginalControls() {
        let preset = NavigationPreset.default
        XCTAssertEqual(preset, .blender)
        XCTAssertEqual(preset.action(button: .middle, modifiers: 0), .orbit)
        XCTAssertEqual(preset.action(button: .middle, modifiers: 8), .pan)
        XCTAssertEqual(preset.action(button: .middle, modifiers: 2), .zoom)
        XCTAssertEqual(preset.action(button: .middle, modifiers: 1), .zoom, "Command counts as Control")
        XCTAssertNil(preset.action(button: .left, modifiers: 0), "A plain left click is for selecting")
        XCTAssertNil(preset.action(button: .right, modifiers: 0))
    }
    func testNoPresetTakesAPlainLeftClick() {
        for preset in NavigationPreset.allCases { XCTAssertNil(preset.action(button: .left, modifiers: 0), preset.title) }
    }
    func testEveryPresetCanOrbitAndPan() {
        let buttons: [NavigationButton] = [.left, .right, .middle], modifiers = [0, 2, 4, 6, 8, 12]
        for preset in NavigationPreset.allCases {
            let actions = buttons.flatMap { button in modifiers.compactMap { preset.action(button: button, modifiers: $0) } }
            XCTAssertTrue(actions.contains(.orbit), preset.title); XCTAssertTrue(actions.contains(.pan), preset.title)
        }
    }
    func testPresetsMatchTheirApps() {
        XCTAssertEqual(NavigationPreset.plasticity.action(button: .middle, modifiers: 0), .orbit)
        XCTAssertEqual(NavigationPreset.plasticity.action(button: .right, modifiers: 0), .pan)
        XCTAssertEqual(NavigationPreset.fusion.action(button: .middle, modifiers: 0), .pan)
        XCTAssertEqual(NavigationPreset.fusion.action(button: .middle, modifiers: 8), .orbit)
        XCTAssertEqual(NavigationPreset.rhino.action(button: .right, modifiers: 0), .orbit)
        XCTAssertEqual(NavigationPreset.zbrush.action(button: .right, modifiers: 0), .orbit)
        XCTAssertEqual(NavigationPreset.zbrush.action(button: .right, modifiers: 4), .pan)
        XCTAssertEqual(NavigationPreset.zbrush.action(button: .right, modifiers: 2), .zoom)
        XCTAssertEqual(NavigationPreset.zbrush.action(button: .right, modifiers: 1), .zoom, "Command counts as Control")
        XCTAssertEqual(NavigationPreset.alias.action(button: .left, modifiers: 12), .orbit)
        XCTAssertEqual(NavigationPreset.cinema4D.action(button: .right, modifiers: 4), .zoom)
        XCTAssertEqual(NavigationPreset.max.action(button: .middle, modifiers: 4), .orbit)
    }
    func testFocusKeyFollowsTheApp() {
        for preset in NavigationPreset.allCases {
            XCTAssertEqual(preset.focusKey, [.maya, .max, .zbrush].contains(preset) ? ShortcutBinding("f") : ShortcutBinding("."), "\(preset)")
        }
        XCTAssertEqual(NavigationPreset.default.focusKey, ShortcutAction.frame.defaultBinding)
    }
}
