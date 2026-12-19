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
// revealed, so 1301 waits until the menu closes. On 1301 it shows the bar only if no
// menu bar is still visible, which matters with several displays. Nothing runs in
// between, so it uses no CPU while idle. The menu bar's window is also read directly
// at startup, after wake and after display changes, the moments a notification could
// be missed.

import AppKit
import SketchyBarMenubarCore

func log(_ message: String) {
    FileHandle.standardError.write(Data("sketchybar-menubar: \(message)\n".utf8))
}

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

let debugEnabled = options.debug
@Sendable func debug(_ message: String) {
    if debugEnabled { log(message) }
}

// MARK: - Startup checks

guard let cli = SketchyBarCLI.find() else {
    log("sketchybar not found on PATH; set SKETCHYBAR_BIN to its full path")
    exit(1)
}
if System.menuBarAutoHide() != true {
    log("warning: \"Automatically hide and show the menu bar\" does not seem to be on;"
        + " the menu bar will always count as showing, so SketchyBar stays hidden")
}
debug("version \(version) on \(System.macOSVersion), using \(cli.path)")

let bar = BarVisibility(commands: cli, log: { log($0) })

@Sendable func resync(_ reason: String) {
    let visible = System.menuBarVisible()
    debug("\(reason): menu bar \(visible ? "shown" : "hidden")")
    bar.setHidden(visible)
}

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
    log("SLSRegisterNotifyProc not found; this macOS version is not supported")
    exit(1)
}
let register = unsafeBitCast(symbol, to: RegisterFn.self)

// 1301 means one menu bar has slid away. With "Displays have separate Spaces" every
// display has its own menu bar, so another one may still be showing, perhaps with a
// menu open. Show the bar only if no menu bar is visible. On macOS 27.3 the menu bar's
// window is already gone when 1301 arrives; check once more shortly after anyway, in
// case a macOS version keeps it a moment longer, so the bar is not left hidden.
@Sendable func menuBarHid() {
    if !System.menuBarVisible() {
        bar.setHidden(false)
        return
    }
    debug("a menu bar is still showing; checking again in 0.5 s")
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { resync("recheck after 1301") }
}

let onNotify: NotifyProc = { type, _, _, _ in
    debug("notification \(type): menu bar \(type == kCGSServerShowBackstopMenuBar ? "shown" : "hidden")")
    if type == kCGSServerShowBackstopMenuBar {
        bar.setHidden(true)  // hiding early is always safe
    } else {
        menuBarHid()
    }
}
for type in [kCGSServerShowBackstopMenuBar, kCGSServerHidBackstopMenuBar] {
    if register(onNotify, type, nil) != 0 {
        log("could not register for notification \(type)")
        exit(1)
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
