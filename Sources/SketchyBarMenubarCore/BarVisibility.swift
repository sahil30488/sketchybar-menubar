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
// @unchecked Sendable: confirmedHidden is only read and written on `queue`.
public final class BarVisibility: @unchecked Sendable {
    private let commands: BarCommands
    private let queue: DispatchQueue
    private let log: @Sendable (String) -> Void

    // What the bar was last confirmed to be. nil means unknown (at start, or after a
    // failed command), so the next request is always applied.
    private var confirmedHidden: Bool? = nil

    public init(
        commands: BarCommands,
        queue: DispatchQueue = DispatchQueue(label: "sketchybar-menubar.commands"),
        log: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        self.commands = commands
        self.queue = queue
        self.log = log
    }

    // Queues the change and returns at once; safe to call from any thread.
    public func setHidden(_ hidden: Bool) {
        queue.async {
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
