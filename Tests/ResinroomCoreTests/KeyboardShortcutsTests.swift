import XCTest
@testable import ResinroomCore

final class KeyboardShortcutsTests: XCTestCase {
    func testDefaultsAreUniqueAndValid() {
        let settings = ShortcutPreferences()
        for action in ShortcutAction.allCases {
            XCTAssertNil(settings.problem(for:action,binding:action.defaultBinding),action.rawValue)
        }
    }
    func testOverridesAndDisabledActionsSurviveCoding() throws {
        var settings = ShortcutPreferences()
        settings.overrides[ShortcutAction.move.rawValue] = .init("t")
        settings.disabled.insert(ShortcutAction.rotate.rawValue)
        let restored = try JSONDecoder().decode(ShortcutPreferences.self,from:JSONEncoder().encode(settings))
        XCTAssertEqual(restored.binding(.move),.init("t"))
        XCTAssertNil(restored.binding(.rotate))
        XCTAssertEqual(restored.binding(.scale),.init("s"))
    }
    func testConflictsIncludeReverseCycleAndFreeClearedBindings() {
        var settings = ShortcutPreferences()
        XCTAssertNotNil(settings.problem(for:.move,binding:.init("r")))
        XCTAssertNotNil(settings.problem(for:.frame,binding:.init("tab",8)))
        XCTAssertNotNil(settings.problem(for:.cycleTool,binding:.init("g",8)))
        settings.disabled.insert(ShortcutAction.rotate.rawValue)
        XCTAssertNil(settings.problem(for:.move,binding:.init("r")))
    }
    func testProtectsTransformInputAndSystemEditing() {
        let settings = ShortcutPreferences()
        for key in ["x","y","z"] {
            XCTAssertNotNil(settings.problem(for:.move,binding:.init(key)))
            XCTAssertNotNil(settings.problem(for:.frame,binding:.init(key,8)))
        }
        for key in ["1",".","-","space","tab"] {
            XCTAssertNotNil(settings.problem(for:.move,binding:.init(key)))
        }
        for key in ["q","w",",","a","c","v","x"] {
            XCTAssertNotNil(settings.problem(for:.importModel,binding:.init(key,1)))
        }
        XCTAssertNotNil(settings.problem(for:.saveProject,binding:.init("p")))
        XCTAssertNotNil(settings.problem(for:.frame,binding:.init("delete")))
        XCTAssertNotNil(settings.problem(for:.frame,binding:.init("\u{1b}")))
        XCTAssertNotNil(settings.problem(for:.frame,binding:.init("return")))
        XCTAssertNotNil(settings.problem(for:.frame,binding:.init("f",16)))
        XCTAssertNil(settings.problem(for:.importModel,binding:.init("k",9)))
        XCTAssertNil(settings.problem(for:.move,binding:.init("t",4)))
    }
}
