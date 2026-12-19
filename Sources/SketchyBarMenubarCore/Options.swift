public let version = "0.1.1"

public struct Options: Equatable, Sendable {
    public var showHelp = false
    public var showVersion = false
    public var debug = false
    public var dumpWindows = false

    public init() {}
}

public enum OptionsError: Error, Equatable, CustomStringConvertible {
    case unknownArgument(String)

    public var description: String {
        switch self {
        case .unknownArgument(let arg): return "unknown argument: \(arg)"
        }
    }
}

// Parses the arguments after the program name.
public func parseOptions(_ args: [String]) throws -> Options {
    var options = Options()
    for arg in args {
        switch arg {
        case "--help", "-h": options.showHelp = true
        case "--version": options.showVersion = true
        case "--debug": options.debug = true
        case "--dump-windows": options.dumpWindows = true
        default: throw OptionsError.unknownArgument(arg)
        }
    }
    return options
}

public let usage = """
    Usage: sketchybar-menubar [options]

    Hides SketchyBar while the native macOS menu bar is showing, including while one of
    its menus is open, and shows SketchyBar again once the menu bar has slid away.
    Requires "Automatically hide and show the menu bar" to be on.

    Options:
      --debug          Log every menu bar event and SketchyBar command to stderr
      --dump-windows   Print the windows at the top of each display as JSON and exit
                       (attach this to bug reports, once with the menu bar hidden and
                       once with it shown)
      --version        Print the version and exit
      --help, -h       Show this help

    Environment:
      SKETCHYBAR_BIN   Full path to the sketchybar binary, if it is not on PATH
    """
