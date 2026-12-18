// Decides from a list of on-screen windows whether the native menu bar is showing.
//
// With "Automatically hide and show the menu bar" on, macOS draws the menu bar in a
// window that is on screen only while it is shown or sliding. Which process owns that
// window, and on which layer, depends on the macOS version:
//
//   macOS 27.2:  "Window Server" on layer 24, at the top of the display while shown.
//                Measured on 27.2.1.
//   macOS 26:    "Control Center" on layer 25, from y = -height (hidden) to 0 (shown).
//                Reported in malpern/sketchybar-toggle#8; not verified here.
//
// A trap on 27.2: while the menu bar is hidden, MenuBarAgent keeps an invisible window
// of the same size on layer 25 at the top of the screen. It is not the menu bar, so
// windows are matched by owner as well as layer.

public struct Rect: Equatable, Codable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

// One on-screen window, in global display coordinates (origin at the top left of the
// main display, y growing downwards), as CGWindowListCopyWindowInfo reports it.
public struct WindowInfo: Equatable, Codable, Sendable {
    public var owner: String
    public var layer: Int
    public var frame: Rect

    public init(owner: String, layer: Int, frame: Rect) {
        self.owner = owner
        self.layer = layer
        self.frame = frame
    }
}

public enum MenuBarDetector {
    public struct Layout: Equatable, Sendable {
        public var owner: String
        public var layer: Int
    }

    public static let knownLayouts: [Layout] = [
        Layout(owner: "Window Server", layer: 24),   // macOS 27.2
        Layout(owner: "Control Center", layer: 25),  // macOS 26 (reported)
    ]

    // Taller than any menu bar, including on displays with a notch.
    static let maxMenuBarHeight = 100.0

    // The display whose menu bar this window is, if it is one: it must have a known
    // owner and layer, be menu-bar height, and span the display's full width.
    public static func display(ofMenuBar window: WindowInfo, displays: [Rect]) -> Rect? {
        let layout = Layout(owner: window.owner, layer: window.layer)
        guard knownLayouts.contains(layout),
              window.frame.height > 0, window.frame.height < maxMenuBarHeight else { return nil }
        return displays.first { display in
            abs(display.x - window.frame.x) < 1 && abs(display.width - window.frame.width) < 1
        }
    }

    // True if any part of a menu bar is inside its display, on any display.
    public static func menuBarVisible(windows: [WindowInfo], displays: [Rect]) -> Bool {
        windows.contains { window in
            guard let display = display(ofMenuBar: window, displays: displays) else { return false }
            let bottom = window.frame.y + window.frame.height
            return bottom > display.y && window.frame.y < display.y + display.height
        }
    }
}
