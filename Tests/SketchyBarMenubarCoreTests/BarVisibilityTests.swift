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

    // Another program changing the bar, without going through BarVisibility.
    func changedElsewhere(hidden: Bool) {
        lock.withLock { _hidden = hidden }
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

    // Something else hid the bar while it was shown. The next "show" must still be sent,
    // and the conflict is reported once.
    func testChangeByAnotherProgramIsDetectedAndOverridden() {
        let fake = FakeBar()
        let logged = LogRecorder()
        let bar = BarVisibility(commands: fake, log: logged.record)
        bar.setHidden(false)
        bar.waitUntilIdle()

        fake.changedElsewhere(hidden: true)
        bar.setHidden(false)
        bar.waitUntilIdle()
        XCTAssertFalse(fake.hidden, "the show request was sent, not skipped")
        XCTAssertEqual(logged.messages.count, 1)
        XCTAssertTrue(logged.messages[0].contains("something else"))
    }

    func testConflictWarningIsLoggedOncePerRun() {
        let fake = FakeBar()
        let logged = LogRecorder()
        let bar = BarVisibility(commands: fake, log: logged.record)
        bar.setHidden(false)
        for _ in 0..<5 {
            bar.waitUntilIdle()
            fake.changedElsewhere(hidden: true)
            bar.setHidden(false)
        }
        bar.waitUntilIdle()
        XCTAssertEqual(logged.messages.count, 1)
    }

    func testNoWarningWhenNothingElseChangedTheBar() {
        let fake = FakeBar()
        let logged = LogRecorder()
        let bar = BarVisibility(commands: fake, log: logged.record)
        for hidden in [true, false, true, false, false, true] { bar.setHidden(hidden) }
        bar.waitUntilIdle()
        XCTAssertTrue(logged.messages.isEmpty)
    }

    // Before the first confirmed change there is nothing to compare with.
    func testNoWarningBeforeTheFirstConfirmedChange() {
        let fake = FakeBar()
        let logged = LogRecorder()
        let bar = BarVisibility(commands: fake, log: logged.record)
        fake.changedElsewhere(hidden: true)
        bar.setHidden(false)
        bar.waitUntilIdle()
        XCTAssertTrue(logged.messages.isEmpty)
        XCTAssertFalse(fake.hidden)
    }

    // Right after login SketchyBar may start after this program, while the pointer rests
    // at the top edge and no further notification comes. The failed request must be
    // retried on its own once SketchyBar is up.
    func testFailedRequestIsRetriedUntilSketchyBarAnswers() {
        let fake = FakeBar()
        let logged = LogRecorder()
        let bar = BarVisibility(commands: fake, log: logged.record, retryInterval: 0.02, retryLimit: 5)
        fake.reachable = false
        bar.setHidden(true)
        bar.waitUntilIdle()
        XCTAssertFalse(fake.hidden)

        fake.reachable = true
        XCTAssertTrue(waitFor { fake.hidden }, "the retry applied the request")
        bar.waitUntilIdle()
        XCTAssertEqual(logged.messages.count, 2)
        XCTAssertTrue(logged.messages[0].contains("trying again"))
        XCTAssertTrue(logged.messages[1].contains("SketchyBar answered"))

        // Once applied, nothing more is sent.
        let sent = fake.commands.count
        Thread.sleep(forTimeInterval: 0.1)
        XCTAssertEqual(fake.commands.count, sent)
    }

    // A newer request replaces the one being retried.
    func testNewerRequestReplacesAPendingRetry() {
        let fake = FakeBar()
        let bar = BarVisibility(commands: fake, retryInterval: 0.02, retryLimit: 5)
        fake.reachable = false
        bar.setHidden(true)
        bar.setHidden(false)
        bar.waitUntilIdle()
        fake.reachable = true
        Thread.sleep(forTimeInterval: 0.15)
        bar.waitUntilIdle()
        XCTAssertFalse(fake.hidden)
        XCTAssertEqual(fake.commands.last, false)
        XCTAssertFalse(fake.commands.dropFirst(2).contains(true), "the old hide was not retried")
    }

    // A SketchyBar that was quit on purpose is not polled forever.
    func testRetriesStopAtTheLimit() {
        let fake = FakeBar()
        let logged = LogRecorder()
        let bar = BarVisibility(commands: fake, log: logged.record, retryInterval: 0.01, retryLimit: 0.05)
        fake.reachable = false
        bar.setHidden(true)
        XCTAssertTrue(waitFor { logged.messages.contains { $0.contains("stops trying") } })
        let sent = fake.commands.count
        Thread.sleep(forTimeInterval: 0.1)
        XCTAssertEqual(fake.commands.count, sent, "no retries after the limit")
    }

    // showNow (on quit) cancels a pending retry, so a stale hide cannot follow it.
    func testShowNowCancelsAPendingRetry() {
        let fake = FakeBar()
        let bar = BarVisibility(commands: fake, retryInterval: 0.02, retryLimit: 5)
        fake.reachable = false
        bar.setHidden(true)
        bar.waitUntilIdle()
        fake.reachable = true
        bar.showNow()
        Thread.sleep(forTimeInterval: 0.1)
        bar.waitUntilIdle()
        XCTAssertFalse(fake.hidden)
        XCTAssertEqual(fake.commands, [true, false])
    }

    // A SketchyBar reload shows the bar while the menu bar is revealed. reapply() hides
    // it again, without a conflict warning or alert.
    func testReapplyRestoresTheBarAfterAReload() {
        let fake = FakeBar()
        let logged = LogRecorder()
        let alerts = LogRecorder()
        let bar = BarVisibility(commands: fake, log: logged.record, alert: alerts.record)
        bar.setHidden(true)
        bar.waitUntilIdle()
        for _ in 0..<3 {
            fake.changedElsewhere(hidden: false)  // the reload
            bar.reapply()
            bar.waitUntilIdle()
            XCTAssertTrue(fake.hidden)
        }
        XCTAssertTrue(logged.messages.isEmpty, "a reload is not a conflict")
        XCTAssertTrue(alerts.messages.isEmpty)
    }

    // Nothing was requested yet, so there is nothing to send again.
    func testReapplyBeforeAnyRequestDoesNothing() {
        let fake = FakeBar()
        let bar = BarVisibility(commands: fake)
        bar.reapply()
        bar.waitUntilIdle()
        XCTAssertTrue(fake.commands.isEmpty)
    }

    // One change by something else can be harmless (a reload), so it only logs.
    func testOneConflictLogsButShowsNoAlert() {
        let fake = FakeBar()
        let alerts = LogRecorder()
        let bar = BarVisibility(commands: fake, alert: alerts.record)
        bar.setHidden(false)
        bar.waitUntilIdle()
        fake.changedElsewhere(hidden: true)
        bar.setHidden(false)
        bar.waitUntilIdle()
        XCTAssertTrue(alerts.messages.isEmpty)
    }

    // A second change means something is fighting over the bar: one alert, never more.
    func testRepeatedConflictsShowOneAlert() {
        let fake = FakeBar()
        let alerts = LogRecorder()
        let bar = BarVisibility(commands: fake, alert: alerts.record)
        bar.setHidden(false)
        for _ in 0..<5 {
            bar.waitUntilIdle()
            fake.changedElsewhere(hidden: true)
            bar.setHidden(false)
        }
        bar.waitUntilIdle()
        XCTAssertEqual(alerts.messages.count, 1)
        XCTAssertTrue(alerts.messages[0].contains("keeps changing"))
    }

    func testNoAlertWhenNothingElseChangedTheBar() {
        let fake = FakeBar()
        let alerts = LogRecorder()
        let bar = BarVisibility(commands: fake, alert: alerts.record)
        for hidden in [true, false, true, false, false, true] { bar.setHidden(hidden) }
        bar.waitUntilIdle()
        XCTAssertTrue(alerts.messages.isEmpty)
    }
}

// Polls until the condition holds, for up to `timeout` seconds.
func waitFor(timeout: TimeInterval = 2, _ condition: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(timeout)
    while Date() < end {
        if condition() { return true }
        Thread.sleep(forTimeInterval: 0.01)
    }
    return condition()
}

final class LogRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var _messages: [String] = []
    var messages: [String] { lock.withLock { _messages } }
    var record: @Sendable (String) -> Void {
        { [self] message in lock.withLock { _messages.append(message) } }
    }

}
