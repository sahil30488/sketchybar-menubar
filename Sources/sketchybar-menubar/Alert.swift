import Foundation

// Shows a problem in a small alert window, because few people read the log. Used only
// for problems the person has to fix, at most once each per run, never for routine
// events.
//
// Why an alert and not a notification banner: a command-line tool has no app bundle, so
// it cannot ask for notification permission itself. Banners sent through osascript come
// from Script Editor, and macOS drops them silently unless Script Editor was allowed to
// post notifications (seen on macOS 27.3). An alert needs no permission.
enum Alert {
    // Shows the alert and returns at once.
    static func show(_ message: String) {
        _ = start(message)
    }

    // Shows the alert and waits until it closes: OK clicked, or 30 s passed. For use just
    // before exiting, when SketchyBar is already shown: launchd may stop a job's leftover
    // processes once the job exits, which would close the alert before anyone saw it.
    static func showAndWait(_ message: String) {
        start(message)?.waitUntilExit()
    }

    private static func start(_ message: String) -> Process? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        // The text goes in as arguments, never into the script, so no message can change
        // what the script does.
        p.arguments = [
            "-e", "on run argv",
            "-e", "display alert (item 1 of argv) message (item 2 of argv) as warning giving up after 30",
            "-e", "end run",
            "sketchybar-menubar", message,
        ]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        return p
    }
}
