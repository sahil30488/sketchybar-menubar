import Foundation
import XCTest
@testable import SketchyBarMenubarCore

// Stands in for SketchyBar. Records every command, and can pretend to be unreachable.
final class FakeBar: BarCommands, @unchecked Sendable {
    private let lock = NSLock()
    private var _commands: [Bool] = []
    private var _hidden = false
    private var _reachable = true
    private let commandDelay: TimeInterval

    init(commandDelay: TimeInterval = 0) {
        self.commandDelay = commandDelay
    }

    var commands: [Bool] { lock.withLock { _commands } }
    var hidden: Bool { lock.withLock { _hidden } }
    var reachable: Bool {
        get { lock.withLock { _reachable } }
        set { lock.withLock { _reachable = newValue } }
    }

    func setHidden(_ hidden: Bool) {
        if commandDelay > 0 { Thread.sleep(forTimeInterval: commandDelay) }
        lock.withLock {
            _commands.append(hidden)
            if _reachable { _hidden = hidden }
        }
    }

    func reportsHidden() -> Bool? {
        lock.withLock { _reachable ? _hidden : nil }
    }
}

final class BarVisibilityTests: XCTestCase {
    func testAppliesRequestsInOrder() {
        let fake = FakeBar(commandDelay: 0.01)  // slow commands make reordering likely
        let bar = BarVisibility(commands: fake)
        let requests = (0..<50).map { $0 % 2 == 0 }
        for hidden in requests { bar.setHidden(hidden) }
        bar.waitUntilIdle()
        XCTAssertEqual(fake.commands, requests)
        XCTAssertEqual(fake.hidden, requests.last)
    }

    func testRequestsFromManyThreadsEndInAConsistentState() {
        let fake = FakeBar()
        let bar = BarVisibility(commands: fake)
        DispatchQueue.concurrentPerform(iterations: 200) { i in bar.setHidden(i % 3 == 0) }
        bar.setHidden(true)
        bar.waitUntilIdle()
        XCTAssertTrue(fake.hidden, "the last request wins")
    }

    func testRepeatedRequestIsSentOnce() {
        let fake = FakeBar()
        let bar = BarVisibility(commands: fake)
        bar.setHidden(true)
        bar.setHidden(true)
        bar.setHidden(true)
        bar.waitUntilIdle()
        XCTAssertEqual(fake.commands, [true])
    }

    // The sketchybar CLI reports success even when SketchyBar is down, so a request
    // that did not take effect must not be remembered as done.
    func testFailedRequestIsRetriedOnTheNextIdenticalRequest() {
        let fake = FakeBar()
        let logged = LogRecorder()
        let bar = BarVisibility(commands: fake, log: logged.record)

        fake.reachable = false
        bar.setHidden(true)
        bar.waitUntilIdle()
        XCTAssertFalse(fake.hidden)
        XCTAssertEqual(logged.messages.count, 1)

        fake.reachable = true
        bar.setHidden(true)  // same request again, e.g. from a resync
        bar.waitUntilIdle()
        XCTAssertTrue(fake.hidden)
        XCTAssertEqual(fake.commands, [true, true])
    }

    func testShowNowRunsAfterQueuedRequests() {
        let fake = FakeBar(commandDelay: 0.02)
        let bar = BarVisibility(commands: fake)
        bar.setHidden(true)
        bar.showNow()
        XCTAssertEqual(fake.commands, [true, false])
        XCTAssertFalse(fake.hidden)
    }

    // After showNow the state is unknown again, so a later hide is not skipped.
    func testHideAfterShowNowIsApplied() {
        let fake = FakeBar()
        let bar = BarVisibility(commands: fake)
        bar.setHidden(false)
        bar.showNow()
        bar.setHidden(false)
        bar.waitUntilIdle()
        XCTAssertEqual(fake.commands, [false, false, false])
    }
}

final class LogRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var _messages: [String] = []
    var messages: [String] { lock.withLock { _messages } }
    var record: @Sendable (String) -> Void {
        { [self] message in lock.withLock { _messages.append(message) } }
    }
}
