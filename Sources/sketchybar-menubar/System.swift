import AppKit
import SketchyBarMenubarCore

// Reads what macOS reports. Window bounds and owner names need no permissions; only
// window titles would need Screen Recording, and they are not used.
enum System {
    static func displays() -> [Rect] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(UInt32(ids.count), &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).map { id in
            let b = CGDisplayBounds(id)
            return Rect(x: b.origin.x, y: b.origin.y, width: b.width, height: b.height)
        }
    }

    static func windows() -> [WindowInfo] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)
            as? [[String: Any]] else { return [] }
        return list.compactMap { w in
            guard let layer = w[kCGWindowLayer as String] as? Int,
                  let b = w[kCGWindowBounds as String] as? [String: Double],
                  let x = b["X"], let y = b["Y"], let width = b["Width"], let height = b["Height"]
            else { return nil }
            let owner = w[kCGWindowOwnerName as String] as? String ?? ""
            return WindowInfo(owner: owner, layer: layer, frame: Rect(x: x, y: y, width: width, height: height))
        }
    }

    static func menuBarVisible() -> Bool {
        MenuBarDetector.menuBarVisible(windows: windows(), displays: displays())
    }

    // The "Automatically hide and show the menu bar" setting, as far as it can be read:
    // true for Always and On Desktop Only, the choices that hide it on the desktop.
    // nil if the key is missing (macOS's default, which means not hidden). Synchronizes
    // first, so a change made in System Settings while this runs is seen.
    static func menuBarAutoHide() -> Bool? {
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        let value = CFPreferencesCopyAppValue("_HIHideMenuBar" as CFString, kCFPreferencesAnyApplication)
        return (value as? NSNumber)?.boolValue
    }

    static var macOSVersion: String {
        ProcessInfo.processInfo.operatingSystemVersionString
    }
}
