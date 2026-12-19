import Foundation

// The two things BarVisibility needs from SketchyBar. The real one runs the sketchybar
// CLI; tests use a fake.
public protocol BarCommands: Sendable {
    func setHidden(_ hidden: Bool)
    // What SketchyBar reports now, or nil if it could not be asked.
    func reportsHidden() -> Bool?
}

// Applies hide/show requests in order. Every command runs on one serial queue, so
// commands reach SketchyBar one at a time and in the order they were requested.
// (Running them on the main thread is unsafe: Process.waitUntilExit keeps the main run
// loop going, so a second notification could start a second command before the first
// one finished.)
//
// @unchecked Sendable: confirmedHidden and conflicts are only read and written on
// `queue`.
public final class BarVisibility: @unchecked Sendable {
    private let commands: BarCommands
    private let queue: DispatchQueue
    private let log: @Sendable (String) -> Void
    private let alert: @Sendable (String) -> Void

    // What the bar was last confirmed to be. nil means unknown (at start, or after a
    // failed command), so the next request is always applied.
    private var confirmedHidden: Bool? = nil
    // How many times something else changed the bar during this run.
    private var conflicts = 0

    public init(
        commands: BarCommands,
        queue: DispatchQueue = DispatchQueue(label: "sketchybar-menubar.commands"),
        log: @escaping @Sendable (String) -> Void = { _ in },
        alert: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        self.commands = commands
        self.queue = queue
        self.log = log
        self.alert = alert
    }

    // Queues the change and returns at once; safe to call from any thread.
    public func setHidden(_ hidden: Bool) {
        queue.async {
            self.checkForOtherChanges()
            guard hidden != self.confirmedHidden else { return }
            self.commands.setHidden(hidden)
            // The sketchybar CLI exits with 0 even when SketchyBar is not running, so
            // remember the new state only if SketchyBar reports it. Otherwise stay
            // unknown, so the next notification or resync tries again.
            if self.commands.reportsHidden() == hidden {
                self.confirmedHidden = hidden
            } else {
                self.confirmedHidden = nil
                self.log("could not set hidden=\(hidden) (is SketchyBar running?)")
            }
        }
    }

    // Asks SketchyBar whether the bar is still as this program last left it. If not,
    // something else changed it, such as sketchybar-toggle, a script or an AeroSpace
    // callback, and the two will fight. Adopts what SketchyBar reports, so a request
    // that matches the old state is not wrongly skipped. Runs only when a request
    // arrives, never on a timer.
    //
    // Logs the first time. Shows an alert only the second time: one change can be
    // harmless (a `sketchybar --reload` while the menu bar shows), but a second one
    // means something really is fighting over the bar.
    private func checkForOtherChanges() {
        guard let expected = confirmedHidden,
              let actual = commands.reportsHidden(),
              actual != expected else { return }
        confirmedHidden = actual
        conflicts += 1
        if conflicts == 2 {
            alert("Something else keeps changing whether SketchyBar is hidden: another tool,"
                + " a script or an AeroSpace callback running `sketchybar --bar hidden=...`."
                + " The two will fight over the bar. Stop the other one. Details are in the log.")
        }
        guard conflicts == 1 else { return }
        log("warning: something else set SketchyBar to hidden=\(actual ? "on" : "off")."
            + " Is another tool, script or AeroSpace callback also running"
            + " `sketchybar --bar hidden=...`? The two will fight over the bar."
            + " (A `sketchybar --reload` while the menu bar shows can also cause this"
            + " once, harmlessly.)")
    }

    // Shows the bar once any queued command has finished, and waits until it is done.
    public func showNow() {
        queue.sync {
            commands.setHidden(false)
            confirmedHidden = nil
        }
    }

    // Blocks until every queued request has been handled. For tests.
    public func waitUntilIdle() {
        queue.sync {}
    }
}
