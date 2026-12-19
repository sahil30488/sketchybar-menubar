import XCTest
@testable import SketchyBarMenubarCore

final class HiddenWatchdogTests: XCTestCase {
    func testDoesNothingUntilStarted() {
        var dog = HiddenWatchdog()
        XCTAssertFalse(dog.tick(menuBarVisible: false))
        XCTAssertFalse(dog.tick(menuBarVisible: false))
    }

    func testMenuBarStillShowingKeepsTheBarHidden() {
        var dog = HiddenWatchdog()
        dog.start()
        for _ in 0..<10 { XCTAssertFalse(dog.tick(menuBarVisible: true)) }
        XCTAssertTrue(dog.active)
    }

    // The window can vanish just before 1301 arrives, so one tick is not enough.
    func testOneTickWithTheMenuBarGoneIsNotEnough() {
        var dog = HiddenWatchdog()
        dog.start()
        XCTAssertFalse(dog.tick(menuBarVisible: false))
        dog.stop()  // 1301 arrived
        XCTAssertFalse(dog.tick(menuBarVisible: false))
    }

    func testTwoTicksWithTheMenuBarGoneShowTheBarOnce() {
        var dog = HiddenWatchdog()
        dog.start()
        XCTAssertFalse(dog.tick(menuBarVisible: false))
        XCTAssertTrue(dog.tick(menuBarVisible: false))
        XCTAssertFalse(dog.active)
        XCTAssertFalse(dog.tick(menuBarVisible: false))
    }

    func testMenuBarShowingAgainResetsTheCount() {
        var dog = HiddenWatchdog()
        dog.start()
        XCTAssertFalse(dog.tick(menuBarVisible: false))
        XCTAssertFalse(dog.tick(menuBarVisible: true))
        XCTAssertFalse(dog.tick(menuBarVisible: false))
        XCTAssertTrue(dog.tick(menuBarVisible: false))
    }

    func testRestartingResetsTheCount() {
        var dog = HiddenWatchdog()
        dog.start()
        XCTAssertFalse(dog.tick(menuBarVisible: false))
        dog.start()  // a new 1302
        XCTAssertFalse(dog.tick(menuBarVisible: false))
        XCTAssertTrue(dog.tick(menuBarVisible: false))
    }
}
