// Moves the pointer to (x, y) in global display coordinates.
// Usage: move <x> <y>. Prints whether this process may post input events.
import ApplicationServices
import CoreGraphics

let x = Double(CommandLine.arguments[1])!, y = Double(CommandLine.arguments[2])!
print("move to (\(x), \(y)), accessibility trusted: \(AXIsProcessTrusted())")
CGEvent(mouseEventSource: nil, mouseType: .mouseMoved,
        mouseCursorPosition: CGPoint(x: x, y: y), mouseButton: .left)?.post(tap: .cghidEventTap)
CGWarpMouseCursorPosition(CGPoint(x: x, y: y))  // fallback that needs no permission
