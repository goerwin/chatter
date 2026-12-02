import Foundation

/// Claude through an Anthropic account: the Messages API at the account's address, with its
/// key from the Keychain. Replies stream, and Claude can search and read the web.
@MainActor
final class AnthropicAPIProvider: AIProvider {
    private let account: Account
    private let model: String
    private let effort: Effort?
    private let instructions: String?
    private let secrets: any SecretStore
    private let session: URLSession

    init(account: Account, model: String, effort: Effort? = nil, instructions: String? = nil, secrets: any SecretStore, session: URLSession = .shared) {
        self.account = account
        self.model = model
        self.effort = effort
        self.instructions = instructions
        self.secrets = secrets
        self.session = session
    }

    func generate(messages: [ChatMessage], onUpdate: @MainActor (String) -> Void) async throws {
        guard let key = secrets.secret(account.secretName), !key.isEmpty else { throw APIRequest.missingKey(account) }
        var reader = AnthropicStreamReader()
        do {
            // A long run of searches pauses the turn; sending back what Claude wrote so far resumes it.
            for _ in 0...Self.maxResumes {
                let next = try request(messages: messages, key: key, resuming: reader.content)
                let bytes = try await APIRequest.send(next, with: session, account: account)
                for try await event in APIRequest.events(bytes) {
                    try Task.checkCancellation()
                    if try reader.read(event) { onUpdate(reader.text) }
                }
                guard reader.stopReason == "pause_turn" else { return }
            }
        } catch ChatGenerationError.refused {
            // A declined reply's partial text isn't an answer.
            onUpdate("")
            throw ChatGenerationError.refused
        }
    }

    private static let maxResumes = 5

    private func request(messages: [ChatMessage], key: String, resuming partialReply: [[String: Any]]) throws -> URLRequest {
        var turns: [[String: Any]] = ChatMessage.context(messages).map { ["role": $0.role.rawValue, "content": $0.content] }
        if !partialReply.isEmpty { turns.append(["role": "assistant", "content": partialReply]) }
        var body: [String: Any] = [
            "model": model,
            "max_tokens": 64000,
            "stream": true,
            "messages": turns,
            "tools": webTools,
        ]
        if let effort { body["output_config"] = ["effort": effort.rawValue] }
        if let instructions, !instructions.isEmpty { body["system"] = instructions }
        // When a safety check declines, the API answers with a fallback model instead.
        // Haiku has no server-side fallback.
        let fallsBack = !model.contains("haiku")
        if fallsBack { body["fallbacks"] = "default" }
        var request = try APIRequest.post(account, path: "v1/messages", key: key, body: body)
        if fallsBack { request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta") }
        return request
    }

    /// Web search and fetch. Newer models get the versions that filter results before reading them.
    private var webTools: [[String: Any]] {
        let filters = model.range(of: #"fable|mythos|(opus|sonnet)-([5-9]|4-[6-9])"#, options: .regularExpression) != nil
        return [
            ["type": filters ? "web_search_20260209" : "web_search_20250305", "name": "web_search", "max_uses": 5],
            ["type": filters ? "web_fetch_20260209" : "web_fetch_20250910", "name": "web_fetch", "max_uses": 5],
        ]
    }
}
