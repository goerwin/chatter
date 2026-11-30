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
        var request = URLRequest(url: account.url.appending(path: "v1/chat/completions"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        account.authorize(&request, key: secrets.secret(account.secretName))
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": model,
            "stream": true,
            "messages": (instructions.map { [["role": "system", "content": $0]] } ?? [])
                + ChatMessage.context(messages).map { ["role": $0.role.rawValue, "content": $0.content] },
        ] as [String: Any])
        let (bytes, response) = try await APIRequest.send(request, with: session, account: account)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            throw ChatGenerationError.failed(APIRequest.openAIError(in: try await APIRequest.body(bytes), status: status, account: account))
        }
        var text = ""
        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard payload != "[DONE]",
                  let event = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any],
                  let choice = (event["choices"] as? [[String: Any]])?.first,
                  let piece = (choice["delta"] as? [String: Any])?["content"] as? String, !piece.isEmpty else { continue }
            text += piece
            onUpdate(text)
        }
        try Task.checkCancellation()
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ChatGenerationError.emptyResponse }
    }
}
