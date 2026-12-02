import Foundation

/// ChatGPT models through the installed Codex (`codex app-server`), using the ChatGPT account
/// you're signed in to there. Each reply is a new, unsaved thread in a read-only sandbox, with
/// your MCP servers off, like a plain chat.
@MainActor
final class CodexProvider: AIProvider {
    static let signInMessage = "Sign in to Codex first: run codex in Terminal, then choose Sign in with ChatGPT."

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

    /// Where Codex is installed, if it is.
    static var installedExecutable: URL? { CommandLineTool.find("codex") }

    /// Starts Codex and checks that you're signed in.
    static func start(executableURL: URL? = nil) async throws -> CodexAppServer {
        guard let executable = executableURL ?? installedExecutable else {
            throw ChatGenerationError.failed("Install Codex and sign in to it to use your ChatGPT login (developers.openai.com/codex).")
        }
        let server = try CodexAppServer(executableURL: executable)
        do {
            try await server.initialize()
            guard try await server.request("account/read")["account"] is [String: Any] else {
                throw ChatGenerationError.failed(signInMessage)
            }
            return server
        } catch {
            server.close()
            throw error
        }
    }

    func generate(messages: [ChatMessage], onUpdate: @MainActor (String) -> Void) async throws {
        let server = try await Self.start(executableURL: executableURL)
        defer { server.close() }
        try await withTaskCancellationHandler {
            try await reply(with: server, to: messages, onUpdate: onUpdate)
        } onCancel: {
            server.terminate()
        }
    }

    private func reply(with server: CodexAppServer, to messages: [ChatMessage], onUpdate: @MainActor (String) -> Void) async throws {
        let config = try await server.request("config/read")["config"] as? [String: Any]
        let servers = (config?["mcp_servers"] as? [String: Any] ?? [:]).keys
        let thread = try await server.request("thread/start", [
            "model": model,
            "ephemeral": true,
            "sandbox": "read-only",
            "approvalPolicy": "never",
            "cwd": FileManager.default.temporaryDirectory.path,
            "baseInstructions": TranscriptPrompt.system(with: instructions),
            "config": Dictionary(uniqueKeysWithValues: servers.map { ("mcp_servers.\($0).enabled", false) }),
        ])
        guard let threadID = (thread["thread"] as? [String: Any])?["id"] as? String else { throw server.stopped() }
        var turn: [String: Any] = [
            "threadId": threadID,
            "input": [["type": "text", "text": TranscriptPrompt.text(for: messages), "text_elements": []]],
        ]
        if let effort { turn["effort"] = effort.rawValue }
        _ = try await server.request("turn/start", turn)

        var text = ""
        var itemID: String?
        var failure: String?
        while let (method, params) = try await server.nextNotification() {
            switch method {
            case "item/agentMessage/delta":
                guard let delta = params["delta"] as? String else { continue }
                // Text from a new message (after a tool call, say) starts a new paragraph.
                if let id = params["itemId"] as? String, id != itemID {
                    if itemID != nil, !text.isEmpty { text += "\n\n" }
                    itemID = id
                }
                text += delta
                onUpdate(text)
            case "error" where params["willRetry"] as? Bool != true:
                failure = (params["error"] as? [String: Any])?["message"] as? String
            case "turn/completed":
                let turn = params["turn"] as? [String: Any]
                if turn?["status"] as? String == "failed" {
                    let message = (turn?["error"] as? [String: Any])?["message"] as? String ?? failure
                    throw ChatGenerationError.failed(message.map { "Codex couldn't answer: \($0)" } ?? "Codex couldn't answer. Retry.")
                }
                try Task.checkCancellation()
                guard !text.isEmpty else { throw ChatGenerationError.emptyResponse }
                return
            default:
                break
            }
        }
        try Task.checkCancellation()
        throw server.stopped()
    }
}
