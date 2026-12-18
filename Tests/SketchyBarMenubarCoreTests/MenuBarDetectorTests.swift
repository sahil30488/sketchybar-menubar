import XCTest
@testable import SketchyBarMenubarCore

// Fixtures are window lists in the shape `sketchybar-menubar --dump-windows` prints.
final class MenuBarDetectorTests: XCTestCase {
    let laptop = Rect(x: 0, y: 0, width: 1470, height: 956)

    func window(_ owner: String, layer: Int, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> WindowInfo {
        WindowInfo(owner: owner, layer: layer, frame: Rect(x: x, y: y, width: w, height: h))
    }

    // MARK: macOS 27.2.1, measured on a MacBook Air with a notch, one display

    func testMacOS27HiddenOnlyHasTheMenuBarAgentShield() {
        let windows = [
            window("MenuBarAgent", layer: 25, 0, 0, 1470, 33),
            window("sketchybar", layer: 3, 8, 0, 1454, 30),
        ]
        XCTAssertFalse(MenuBarDetector.menuBarVisible(windows: windows, displays: [laptop]))
    }

    func testMacOS27ShownHasTheWindowServerMenuBar() {
        let windows = [
            window("Window Server", layer: 24, 0, 0, 1470, 33),
            window("sketchybar", layer: 3, 8, 0, 1454, 30),
        ]
        XCTAssertTrue(MenuBarDetector.menuBarVisible(windows: windows, displays: [laptop]))
    }

    // The shield has the menu bar's exact size and position; only its owner differs.
    func testMenuBarAgentShieldIsNeverTheMenuBar() {
        let shield = window("MenuBarAgent", layer: 25, 0, 0, 1470, 33)
        XCTAssertNil(MenuBarDetector.display(ofMenuBar: shield, displays: [laptop]))
    }

    // MARK: macOS 26.7.3 and 15.8.3, from GitHub Actions runners (menu bar always shown)

    let runnerDisplay = Rect(x: 0, y: 0, width: 1024, height: 768)

    func testMacOS26RunnerShown() {
        let windows = [
            window("Control Center", layer: 25, 805, 0, 31, 30),
            window("Control Center", layer: 25, 836, 0, 42, 30),
            window("Control Center", layer: 25, 878, 0, 146, 30),
            window("Window Server", layer: 24, 0, 0, 1024, 30),
        ]
        XCTAssertTrue(MenuBarDetector.menuBarVisible(windows: windows, displays: [runnerDisplay]))
    }

    func testMacOS15RunnerShown() {
        let windows = [
            window("Spotlight", layer: 25, 813, 0, 31, 24),
            window("Control Center", layer: 25, 844, 0, 34, 24),
            window("Control Center", layer: 25, 878, 0, 146, 24),
            window("Window Server", layer: 24, 0, 0, 1024, 24),
        ]
        XCTAssertTrue(MenuBarDetector.menuBarVisible(windows: windows, displays: [runnerDisplay]))
    }

    // The status icon windows alone (as while the menu bar window has slid away) do not
    // count as the menu bar.
    func testStatusIconWindowsAreNotTheMenuBar() {
        let windows = [
            window("Control Center", layer: 25, 836, 0, 42, 30),
            window("Control Center", layer: 25, 878, 0, 146, 30),
        ]
        XCTAssertFalse(MenuBarDetector.menuBarVisible(windows: windows, displays: [runnerDisplay]))
    }

    // MARK: Sliding

    // While it slides, the menu bar window moves from y = -height to 0.
    func testSlidingMenuBarCountsAsShownUntilFullyGone() {
        let states: [(y: Double, visible: Bool)] = [(-33, false), (-40, false), (-24, true), (-6, true), (0, true)]
        for state in states {
            let windows = [window("Window Server", layer: 24, 0, state.y, 1470, 33)]
            XCTAssertEqual(
                MenuBarDetector.menuBarVisible(windows: windows, displays: [laptop]), state.visible,
                "menu bar window at y = \(state.y)"
            )
        }
    }

    // MARK: Matching rules

    func testUnknownOwnerOrLayerIsIgnored() {
        let windows = [
            window("Window Server", layer: 25, 0, 0, 1470, 33),
            window("SomeApp", layer: 24, 0, 0, 1470, 33),
        ]
        XCTAssertFalse(MenuBarDetector.menuBarVisible(windows: windows, displays: [laptop]))
    }

    func testFullScreenWindowServerWindowIsNotTheMenuBar() {
        let windows = [window("Window Server", layer: 24, 0, 0, 1470, 956)]
        XCTAssertFalse(MenuBarDetector.menuBarVisible(windows: windows, displays: [laptop]))
    }

    // macOS 15.8.3 and 26.7.3 runners with auto-hide on and the menu bar hidden: no
    // candidate windows are left at all (the status icons leave with the menu bar, and
    // these versions have no MenuBarAgent shield).
    func testMacOS15And26RunnersHidden() {
        XCTAssertFalse(MenuBarDetector.menuBarVisible(windows: [], displays: [runnerDisplay]))
    }

    // MARK: Several displays (synthetic layouts)

    // An external display placed above the laptop has negative y coordinates.
    func testMenuBarOnADisplayAboveTheMainOne() {
        let external = Rect(x: 0, y: -1440, width: 2560, height: 1440)
        let shown = [window("Window Server", layer: 24, 0, -1440, 2560, 33)]
        let hidden = [window("Window Server", layer: 24, 0, -1473, 2560, 33)]
        XCTAssertTrue(MenuBarDetector.menuBarVisible(windows: shown, displays: [laptop, external]))
        XCTAssertFalse(MenuBarDetector.menuBarVisible(windows: hidden, displays: [laptop, external]))
    }

    func testMenuBarOnADisplayToTheRight() {
        let external = Rect(x: 1470, y: -200, width: 1920, height: 1080)
        let shown = [window("Window Server", layer: 24, 1470, -200, 1920, 25)]
        XCTAssertTrue(MenuBarDetector.menuBarVisible(windows: shown, displays: [laptop, external]))
    }

    // Must match a display by position too, not just by width.
    func testWindowMustLineUpWithADisplay() {
        let shifted = [window("Window Server", layer: 24, 300, 0, 1470, 33)]
        XCTAssertFalse(MenuBarDetector.menuBarVisible(windows: shifted, displays: [laptop]))
    }
}
