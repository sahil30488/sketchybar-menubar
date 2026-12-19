// Decides when SketchyBar has been left hidden by mistake: the menu bar has slid away,
// but notification 1301 never arrived. That could happen if a macOS update changes the
// notifications, and a bar stuck hidden is hard to diagnose.
//
// It runs only while SketchyBar is hidden, so it costs nothing while idle. The caller
// calls tick() on a timer while it is active. One tick that finds the menu bar gone is
// not enough, because the window disappears a moment before 1301 arrives; two in a row
// are.
public struct HiddenWatchdog {
    public private(set) var active = false
    private var sawMenuBarGone = false

    public init() {}

    public mutating func start() {
        active = true
        sawMenuBarGone = false
    }

    public mutating func stop() {
        active = false
        sawMenuBarGone = false
    }

    // Returns true when the bar should be shown. The watchdog then stops itself.
    public mutating func tick(menuBarVisible: Bool) -> Bool {
        guard active else { return false }
        if menuBarVisible {
            sawMenuBarGone = false
            return false
        }
        if sawMenuBarGone {
            stop()
            return true
        }
        sawMenuBarGone = true
        return false
    }
}
