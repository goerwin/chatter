import Foundation

/// Claude through the installed Claude Code (`claude -p`), using the account you're signed
/// in to there. It runs like a plain chat: no plugins or saved sessions, and no tools but web
/// search and fetch, which it may use without asking.
@MainActor
final class ClaudeCodeProvider: AIProvider {
    private let model: String
    private let effort: Effort?
    private let instructions: String?
    private let executableURL: URL?

    init(model: String, effort: Effort? = nil, instructions: String? = nil, executableURL: URL? = nil) {
        self.model = model
        self.effort = effort
        self.instructions = instructions
        self.executableURL = executableURL
    }

    /// Where Claude Code is installed, if it is.
    static var installedExecutable: URL? {
        CommandLineTool.find("claude", alsoIn: [FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/local").path])
    }

    func generate(messages: [ChatMessage], onUpdate: @MainActor (String) -> Void) async throws {
        guard let executable = executableURL ?? Self.installedExecutable else {
            throw ChatGenerationError.failed("Install Claude Code and sign in to it to use your Claude login (claude.com/claude-code).")
        }
        let process = Process()
        process.executableURL = executable
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        process.arguments = [
            "-p", "--model", model,
            "--setting-sources", "", "--strict-mcp-config", "--disable-slash-commands",
            "--tools", "WebSearch,WebFetch", "--allowedTools", "WebSearch,WebFetch",
            "--no-session-persistence", "--system-prompt", TranscriptPrompt.system(with: instructions),
            "--output-format", "stream-json", "--include-partial-messages", "--verbose",
        ] + (effort.map { ["--effort", $0.rawValue] } ?? [])
        process.environment = CommandLineTool.environment
        let input = Pipe(), output = Pipe(), errors = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        // The prompt goes through standard input, so long chats aren't limited by argument size.
        try input.fileHandleForWriting.write(contentsOf: Data(TranscriptPrompt.text(for: messages).utf8))
        try input.fileHandleForWriting.close()

        var reader = AnthropicStreamReader()
        var failure: String?
        do {
            try await withTaskCancellationHandler {
                for try await line in output.fileHandleForReading.bytes.lines {
                    guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
                    switch object["type"] as? String {
                    case "stream_event":
                        if let event = object["event"] as? [String: Any], try reader.read(event) { onUpdate(reader.text) }
                    case "result" where object["is_error"] as? Bool == true:
                        failure = object["result"] as? String
                    default:
                        break
                    }
                }
            } onCancel: {
                process.terminate()
            }
        } catch ChatGenerationError.refused {
            process.terminate()
            onUpdate("")
            throw ChatGenerationError.refused
        }
        process.waitUntilExit()
        try Task.checkCancellation()
        if let failure {
            throw ChatGenerationError.failed(Self.message(forFailure: failure))
        }
        guard process.terminationStatus == 0 else {
            let detail = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            throw ChatGenerationError.failed(Self.message(forFailure: detail))
        }
    }

    private static func message(forFailure detail: String) -> String {
        let detail = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        if detail.localizedCaseInsensitiveContains("login") || detail.localizedCaseInsensitiveContains("log in") {
            return "Sign in to Claude Code first: run claude in Terminal, then /login."
        }
        let last = detail.split(whereSeparator: \.isNewline).last.map(String.init)
        return last.map { "Claude Code couldn't answer: \($0)" } ?? "Claude Code couldn't answer. Retry."
    }
}
