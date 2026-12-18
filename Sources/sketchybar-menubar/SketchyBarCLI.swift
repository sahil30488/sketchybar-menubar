import Foundation
import SketchyBarMenubarCore

// Runs the sketchybar command-line tool.
struct SketchyBarCLI: BarCommands {
    let path: String

    // $SKETCHYBAR_BIN if set, else the first match on $PATH or in the usual install
    // folders (Homebrew on Apple silicon and Intel, Nix, MacPorts).
    static func find(environment env: [String: String] = ProcessInfo.processInfo.environment) -> SketchyBarCLI? {
        let fm = FileManager.default
        if let custom = env["SKETCHYBAR_BIN"] {
            return fm.isExecutableFile(atPath: custom) ? SketchyBarCLI(path: custom) : nil
        }
        let pathDirs = (env["PATH"] ?? "").split(separator: ":").map(String.init)
        let fallbacks = ["/opt/homebrew/bin", "/usr/local/bin", "/run/current-system/sw/bin", "/opt/local/bin"]
        return (pathDirs + fallbacks)
            .map { $0 + "/sketchybar" }
            .first { fm.isExecutableFile(atPath: $0) }
            .map(SketchyBarCLI.init(path:))
    }

    func setHidden(_ hidden: Bool) {
        run(["--bar", "hidden=\(hidden ? "on" : "off")"])
    }

    func reportsHidden() -> Bool? {
        guard let json = run(["--query", "bar"])?.data(using: .utf8),
              let bar = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let hidden = bar["hidden"] as? String else { return nil }
        return hidden == "on"
    }

    // Runs sketchybar and returns its output, or nil if it could not be started.
    @discardableResult
    private func run(_ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        // The CLI aborts without $USER, which a bare launchd environment may lack.
        var env = ProcessInfo.processInfo.environment
        if env["USER"] == nil { env["USER"] = NSUserName() }
        p.environment = env
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8)
    }
}
