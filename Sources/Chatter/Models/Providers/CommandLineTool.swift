import Foundation

/// Command-line tools Chatter runs, like `claude` and `codex`. Apps opened from Finder don't get
/// your shell's PATH, so this looks in the usual install folders.
enum CommandLineTool {
    /// Where the tool is installed, if it is.
    static func find(_ name: String, alsoIn folders: [String] = []) -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return (["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"] + folders)
            .map { URL(fileURLWithPath: $0).appending(path: name) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// This app's environment with the usual install folders on PATH, so a tool can find what it
    /// runs (like `node`).
    static var environment: [String: String] {
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = ["/opt/homebrew/bin", "/usr/local/bin", environment["PATH"] ?? "/usr/bin:/bin"].joined(separator: ":")
        return environment
    }
}
