import XCTest
@testable import SketchyBarMenubarCore

final class OptionsTests: XCTestCase {
    func testNoArgumentsMeansDefaults() throws {
        XCTAssertEqual(try parseOptions([]), Options())
    }

    func testEveryFlag() throws {
        let options = try parseOptions(["--debug", "--dump-windows", "--resync", "--version", "-h"])
        XCTAssertTrue(options.debug)
        XCTAssertTrue(options.resync)
        XCTAssertTrue(options.dumpWindows)
        XCTAssertTrue(options.showVersion)
        XCTAssertTrue(options.showHelp)
    }

    func testUnknownArgumentIsAnError() {
        XCTAssertThrowsError(try parseOptions(["--trigger-zone"])) { error in
            XCTAssertEqual(error as? OptionsError, .unknownArgument("--trigger-zone"))
        }
    }
}
