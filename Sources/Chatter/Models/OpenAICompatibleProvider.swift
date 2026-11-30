import Foundation

/// A model behind an OpenAI-compatible account (Chat Completions), like Ollama, LM Studio or a
/// gateway. The key is optional: local servers take none. Replies stream.
@MainActor
final class OpenAICompatibleProvider: AIProvider {
    private let account: Account
    private let model: String
    private let instructions: String?
    private let secrets: any SecretStore
    private let session: URLSession

    var preparationMessage: String { "Loading \(model)…" }

    init(account: Account, model: String, instructions: String? = nil, secrets: any SecretStore, session: URLSession = .shared) {
        self.account = account
        self.model = model
        self.instructions = instructions
        self.secrets = secrets
        self.session = session
    }

    func generate(messages: [ChatMessage], onUpdate: @MainActor (String) -> Void) async throws {
        let request = try APIRequest.post(account, path: "v1/chat/completions", key: secrets.secret(account.secretName), body: [
            "model": model,
            "stream": true,
            "messages": (instructions.map { [["role": "system", "content": $0]] } ?? [])
                + ChatMessage.context(messages).map { ["role": $0.role.rawValue, "content": $0.content] },
        ])
        var text = ""
        // The stream ends with `data: [DONE]`, which isn't JSON, so it's skipped.
        for try await event in APIRequest.events(try await APIRequest.send(request, with: session, account: account)) {
            try Task.checkCancellation()
            guard let choice = (event["choices"] as? [[String: Any]])?.first,
                  let piece = (choice["delta"] as? [String: Any])?["content"] as? String, !piece.isEmpty else { continue }
            text += piece
            onUpdate(text)
        }
    }
}
