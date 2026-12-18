// Decides from a list of on-screen windows whether the native menu bar is showing.
//
// macOS draws the menu bar in a "Window Server" window on layer 24 that spans the
// display's width. With "Automatically hide and show the menu bar" on, that window is
// on screen only while the menu bar is shown or sliding. Seen on:
//
//   macOS 27.2.1  (1470 x 33, notched laptop; hidden and shown)
//   macOS 26.7.3  (1024 x 30, GitHub Actions runner; shown)
//   macOS 15.8.3  (1024 x 24, GitHub Actions runner; shown)
//
// Two look-alikes to ignore, so windows are matched by owner, layer and full width:
// - Control Center draws each menu bar status icon (Wi-Fi, clock, ...) in its own small
//   window on layer 25, which slides along with the menu bar.
// - On 27.2, while the menu bar is hidden, MenuBarAgent keeps an invisible window of
//   the menu bar's exact size on layer 25 at the top of the screen.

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
        Layout(owner: "Window Server", layer: 24),  // macOS 15.8 to 27.2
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
