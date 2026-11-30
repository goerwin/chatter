import Foundation

/// Claude through the installed Claude Code (`claude -p`), using the account you're signed
/// in to there. It runs without tools, plugins or saved sessions, like a plain chat.
@MainActor
final class ClaudeCodeProvider: AIProvider {
    private static let systemPrompt = """
    You are a helpful assistant in Chatter, a chat app. Use Markdown when it helps. \
    When earlier messages are included, they are this chat so far: continue it and reply to the last message.
    """

    private let model: String
    private let effort: Effort?
    private let instructions: String?
    private let executableURL: URL?

    var preparationMessage: String { "Asking Claude Code…" }

    init(model: String, effort: Effort? = nil, instructions: String? = nil, executableURL: URL? = nil) {
        self.model = model
        self.effort = effort
        self.instructions = instructions
        self.executableURL = executableURL
    }

    /// Where Claude Code is installed, if it is.
    static var installedExecutable: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(home)/.claude/local/claude"]
            .map { URL(fileURLWithPath: $0) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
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
            "--setting-sources", "", "--strict-mcp-config", "--disable-slash-commands", "--tools", "",
            "--no-session-persistence", "--system-prompt", [Self.systemPrompt, instructions].compactMap { $0 }.joined(separator: "\n\n"),
            "--output-format", "stream-json", "--include-partial-messages", "--verbose",
        ] + (effort.map { ["--effort", $0.rawValue] } ?? [])
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = ["/opt/homebrew/bin", "/usr/local/bin", environment["PATH"] ?? "/usr/bin:/bin"].joined(separator: ":")
        process.environment = environment
        let input = Pipe(), output = Pipe(), errors = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        // The prompt goes through standard input, so long chats aren't limited by argument size.
        try input.fileHandleForWriting.write(contentsOf: Data(Self.prompt(for: messages).utf8))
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
        guard !reader.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ChatGenerationError.emptyResponse }
    }

    /// The chat as one prompt: Claude Code takes a single message, so earlier turns come first.
    static func prompt(for messages: [ChatMessage]) -> String {
        let messages = ChatMessage.context(messages)
        guard let last = messages.last else { return "" }
        let history = messages.dropLast().map { "<\($0.role.rawValue)>\n\($0.content)\n</\($0.role.rawValue)>" }
        guard !history.isEmpty else { return last.content }
        return "<earlier_messages>\n\(history.joined(separator: "\n"))\n</earlier_messages>\n\n\(last.content)"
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
