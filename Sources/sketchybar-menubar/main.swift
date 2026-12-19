// sketchybar-menubar: hides SketchyBar while the native macOS menu bar is showing.
//
// Why not track the pointer? Opening a menu moves the pointer down into the menu while
// the menu bar stays shown, so pointer-based tools show SketchyBar on top of it.
// Following the menu bar itself also covers clicks on menu bar icons and apps that
// reveal the menu bar on their own.
//
// How: the window server (SkyLight, a private framework) sends notification 1302
// (kCGSServerShowBackstopMenuBar) when the auto-hidden menu bar is revealed, and 1301
// (kCGSServerHidBackstopMenuBar) once it has slid away. An open menu keeps the menu bar
// revealed, so 1301 waits until the menu closes. Nothing runs in between, so it uses
// no CPU while idle. The menu bar's window is also read directly
// at startup, after wake and after display changes, the moments a notification could
// be missed.
//
// If a macOS update breaks this, SketchyBar should end up visible, never stuck hidden:
// failures at startup show the bar before exiting, and while the bar is hidden a
// watchdog shows it again if the menu bar goes away without 1301.
//
// Problems the person has to fix (a conflict, auto-hide off, an unsupported macOS) are
// logged and also shown in an alert window, at most once each per run.

import AppKit
import SketchyBarMenubarCore

func log(_ message: String) {
    FileHandle.standardError.write(Data("sketchybar-menubar: \(message)\n".utf8))
}

// SIGUSR1 means "SketchyBar was reloaded" (sent by `--resync`). Its default action
// ends the process, so ignore it from the very start; a handler is added below, and a
// signal that comes before it is covered by the startup resync.
signal(SIGUSR1, SIG_IGN)

// MARK: - Options

let options: Options
do {
    options = try parseOptions(Array(CommandLine.arguments.dropFirst()))
} catch {
    log("\(error)")
    print(usage)
    exit(2)
}
if options.showHelp { print(usage); exit(0) }
if options.showVersion { print("sketchybar-menubar \(version)"); exit(0) }

if options.dumpWindows {
    // Only windows that could be a menu bar: high layers, short, near a display's top.
    let displays = System.displays()
    let candidates = System.windows().filter { w in
        w.layer >= 20 && w.frame.height < 100
            && displays.contains { abs(w.frame.y - $0.y) < 100 }
    }
    let report: [String: Any] = [
        "macOS": System.macOSVersion,
        "menuBarVisible": MenuBarDetector.menuBarVisible(windows: candidates, displays: displays),
        "displays": displays.map { ["x": $0.x, "y": $0.y, "width": $0.width, "height": $0.height] },
        "windows": candidates.map { w in
            ["owner": w.owner, "layer": w.layer,
             "x": w.frame.x, "y": w.frame.y, "width": w.frame.width, "height": w.frame.height] as [String: Any]
        },
    ]
    let json = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
    print(String(decoding: json, as: UTF8.self))
    exit(0)
}

let lockPath = FileManager.default.temporaryDirectory
    .appendingPathComponent("sketchybar-menubar.lock").path

// MARK: - --resync

// Run from the end of sketchybarrc, so on every SketchyBar start, reload and restart.
// A reload sets the bar back to visible and nothing tells this program, so the running
// copy is asked to set it again. The running copy is the one holding the lock, and its
// PID is in the lock file. Exits at once and quietly if none is running, so it never
// slows down or breaks sketchybarrc.
if options.resync {
    let fd = open(lockPath, O_RDONLY)
    // Getting a shared lock means no running copy holds the exclusive one.
    guard fd >= 0, flock(fd, LOCK_SH | LOCK_NB) != 0 else { exit(0) }
    guard let text = try? String(contentsOfFile: lockPath, encoding: .utf8),
          let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)),
          pid > 0 else { exit(0) }
    // Make sure the PID still belongs to this program before signalling it.
    var name = [CChar](repeating: 0, count: 64)
    guard proc_name(pid, &name, UInt32(name.count)) > 0,
          String(cString: name) == "sketchybar-menubar" else { exit(0) }
    kill(pid, SIGUSR1)
    exit(0)
}

// MARK: - One copy at a time

// Two copies would fight over the bar, for example the brew service and a copy started
// from sketchybarrc. An exclusive lock on a file decides which one runs; macOS releases
// it when the holder exits, even after a crash. It retries for 3 s first, because
// `pkill -x sketchybar-menubar; sketchybar-menubar &` (from the README) starts the new
// copy before the old one has finished exiting. A copy that gives up exits without
// touching the bar, which the other copy owns.
let lockFD = open(lockPath, O_RDWR | O_CREAT, 0o644)
if lockFD >= 0 {
    var locked = flock(lockFD, LOCK_EX | LOCK_NB) == 0
    for _ in 0..<30 where !locked {
        usleep(100_000)
        locked = flock(lockFD, LOCK_EX | LOCK_NB) == 0
    }
    if !locked {
        let holder = (try? String(contentsOfFile: lockPath, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "?"
        log("another sketchybar-menubar is already running (PID \(holder)), so this one exits."
            + " Run only one: either `brew services start sketchybar-menubar` or a copy"
            + " started from sketchybarrc")
        Alert.showAndWait("Another copy is already running (PID \(holder)), so this one quit."
            + " Run only one: either the brew service or a copy started from your sketchybarrc.")
        exit(1)
    }
    ftruncate(lockFD, 0)
    _ = "\(getpid())\n".withCString { write(lockFD, $0, strlen($0)) }
} else {
    log("warning: could not open \(lockPath), so a second copy would not be noticed")
}

let debugEnabled = options.debug
@Sendable func debug(_ message: String) {
    if debugEnabled { log(message) }
}

// MARK: - Startup checks

guard let cli = SketchyBarCLI.find() else {
    log("sketchybar not found on PATH; set SKETCHYBAR_BIN to its full path")
    Alert.showAndWait("The sketchybar command was not found, so this quit. Install"
        + " SketchyBar, or set SKETCHYBAR_BIN to the full path of the sketchybar binary.")
    exit(1)
}
// sketchybar-toggle is the tool most users come from. Running both makes them fight.
for (pid, name) in System.processNames() where name == "sketchybar-toggle" {
    log("warning: sketchybar-toggle is also running (PID \(pid)). It hides and shows"
        + " SketchyBar too, so the two will fight. Stop it, and remove it from sketchybarrc"
        + " or `brew services stop sketchybar-toggle`")
    Alert.show("sketchybar-toggle is also running (PID \(pid)). It hides and shows SketchyBar"
        + " too, so the two will fight over the bar. Stop it, and remove it from your"
        + " sketchybarrc or run `brew services stop sketchybar-toggle`.")
}
debug("version \(version) on \(System.macOSVersion), using \(cli.path)")

let bar = BarVisibility(commands: cli, log: { log($0) }, alert: { Alert.show($0) })

// While SketchyBar is hidden, checks the menu bar's window every 2 s, in case the menu
// bar slid away without notification 1301. Nothing runs while the bar is shown, which
// is almost all the time. In a full-screen app the window always looks visible, so the
// watchdog never fires there: it cannot help, but it cannot show the bar wrongly either.
// Only main-queue code touches `state` and `timer`.
final class Watchdog: @unchecked Sendable {
    private var state = HiddenWatchdog()
    private var timer: DispatchSourceTimer?

    func barHidden(_ hidden: Bool) {
        onMain { [self] in hidden ? start() : stop() }
    }

    private func start() {
        state.start()
        guard timer == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now() + 2, repeating: 2, leeway: .milliseconds(500))
        t.setEventHandler { [self] in
            quitIfAutoHideOff()
            guard state.tick(menuBarVisible: System.menuBarVisible()) else { return }
            stop()
            log("warning: the menu bar is gone but notification 1301 never arrived, so"
                + " SketchyBar is shown again. macOS may have changed; please open an issue"
                + " with this log")
            Alert.show("The menu bar went away without the usual signal from macOS, so"
                + " SketchyBar was shown again. macOS may have changed. Please open an issue"
                + " on GitHub with the log.")
            bar.setHidden(false)
        }
        t.resume()
        timer = t
    }

    private func stop() {
        state.stop()
        timer?.cancel()
        timer = nil
    }

    private func onMain(_ work: @escaping @Sendable () -> Void) {
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }
}
let watchdog = Watchdog()

@Sendable func setBarHidden(_ hidden: Bool) {
    bar.setHidden(hidden)
    watchdog.barHidden(hidden)
}

@Sendable func resync(_ reason: String) {
    let visible = System.menuBarVisible()
    debug("\(reason): menu bar \(visible ? "shown" : "hidden")")
    setBarHidden(visible)
}

// For failures after startup checks: show the bar, so it is never left hidden, tell the
// person why, then quit.
func fail(_ message: String, alert: String) -> Never {
    log(message)
    bar.showNow()
    Alert.showAndWait(alert)
    exit(1)
}

func failUnsupported(_ message: String) -> Never {
    fail("\(message); this macOS version is not supported",
         alert: "This macOS version is not supported (\(message)), so SketchyBar is"
        + " left visible and this quit. Please open an issue on GitHub with the log.")
}

// With auto-hide off the menu bar never slides away, so there is nothing to do, and
// running anyway would keep SketchyBar hidden for good. Checked at startup and, while
// the bar is hidden, by the watchdog, in case the setting is turned off later.
func quitIfAutoHideOff() {
    guard System.menuBarAutoHide() != true else { return }
    fail("\"Automatically hide and show the menu bar\" is not set to Always or On Desktop"
        + " Only (_HIHideMenuBar is not 1), so SketchyBar is left visible and this exits."
        + " Turn the setting on in System Settings, then run"
        + " `brew services restart sketchybar-menubar`",
         alert: "\"Automatically hide and show the menu bar\" is off, so there is nothing to"
            + " do: SketchyBar is left visible and this quit. Turn the setting on in System"
            + " Settings, then run `brew services restart sketchybar-menubar`. Or, if you"
            + " want it off, run `brew services stop sketchybar-menubar`.")
}
quitIfAutoHideOff()

// MARK: - Restore the bar on quit

// On quit (Ctrl+C, kill, logout, `brew services stop`), show the bar before exiting.
// Otherwise quitting while the menu bar is showing would leave SketchyBar hidden.
var signalSources: [DispatchSourceSignal] = []
for sig in [SIGTERM, SIGINT, SIGHUP] {
    signal(sig, SIG_IGN)  // stop the default action, so the source below handles it
    let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    source.setEventHandler {
        debug("signal \(sig): showing the bar and exiting")
        bar.showNow()
        exit(0)
    }
    source.resume()
    signalSources.append(source)
}

// SIGUSR1, from `sketchybar-menubar --resync` in sketchybarrc: SketchyBar was started,
// reloaded or restarted, and shows the bar again. Set it as the menu bar requires.
let resyncSource = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
resyncSource.setEventHandler {
    debug("SketchyBar reloaded: setting the bar again")
    bar.reapply()
}
resyncSource.resume()

// MARK: - Menu bar notifications

// Names from the reverse-engineered window server headers (NUIKit/CGSInternal,
// CGSEvent.h, 2015). The "backstop" menu bar is the one that slides down while it is
// normally hidden: over full-screen apps, or with auto-hide on. Apple's own binaries
// still contain these names on macOS 27.3.
let kCGSServerHidBackstopMenuBar: UInt32 = 1301
let kCGSServerShowBackstopMenuBar: UInt32 = 1302

// Load the private registration call at runtime, so a missing symbol fails with a clear
// message instead of preventing the program from starting.
typealias NotifyProc = @convention(c) (UInt32, UnsafeMutableRawPointer?, Int, UnsafeMutableRawPointer?) -> Void
typealias RegisterFn = @convention(c) (NotifyProc, UInt32, UnsafeMutableRawPointer?) -> Int32
guard let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW),
      let symbol = dlsym(skyLight, "SLSRegisterNotifyProc") else {
    failUnsupported("SLSRegisterNotifyProc not found")
}
let register = unsafeBitCast(symbol, to: RegisterFn.self)

let onNotify: NotifyProc = { type, _, _, _ in
    debug("notification \(type): menu bar \(type == kCGSServerShowBackstopMenuBar ? "shown" : "hidden")")
    // 1301 is trusted as it is, without checking the menu bar's window first. In a
    // full-screen app macOS adds a second menu bar window that stays at the top of the
    // screen even while the menu bar is hidden, so the window check would keep the bar
    // hidden there until the app leaves full screen (seen on macOS 27.3).
    setBarHidden(type == kCGSServerShowBackstopMenuBar)
}
for type in [kCGSServerShowBackstopMenuBar, kCGSServerHidBackstopMenuBar] {
    if register(onNotify, type, nil) != 0 {
        failUnsupported("could not register for notification \(type)")
    }
}

resync("startup")

let workspaceCenter = NSWorkspace.shared.notificationCenter
workspaceCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in resync("wake") }
workspaceCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { _ in resync("screens woke") }
NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in resync("displays changed") }

// The notifications are delivered through the app run loop, so run as a hidden app.
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
app.run()
