import Foundation

/// Claude through an Anthropic account: the Messages API at the account's address, with its
/// key from the Keychain. Replies stream.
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
        let bytes = try await APIRequest.send(request(messages: messages, key: key), with: session, account: account)
        var reader = AnthropicStreamReader()
        do {
            for try await event in APIRequest.events(bytes) {
                try Task.checkCancellation()
                if try reader.read(event) { onUpdate(reader.text) }
            }
        } catch ChatGenerationError.refused {
            // A declined reply's partial text isn't an answer.
            onUpdate("")
            throw ChatGenerationError.refused
        }
    }

    private func request(messages: [ChatMessage], key: String) throws -> URLRequest {
        var body: [String: Any] = [
            "model": model,
            "max_tokens": 64000,
            "stream": true,
            "messages": ChatMessage.context(messages).map { ["role": $0.role.rawValue, "content": $0.content] },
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
}
