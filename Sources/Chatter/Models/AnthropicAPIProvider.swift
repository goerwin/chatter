import Foundation

/// Claude through the Anthropic API, with the API key from the Keychain. Replies stream.
@MainActor
final class AnthropicAPIProvider: AIProvider {
    static let apiKeyName = "anthropic-api-key"
    private static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!

    private let model: String
    private let effort: Effort?
    private let instructions: String?
    private let secrets: any SecretStore
    private let session: URLSession

    init(model: String, effort: Effort? = nil, instructions: String? = nil, secrets: any SecretStore, session: URLSession = .shared) {
        self.model = model
        self.effort = effort
        self.instructions = instructions
        self.secrets = secrets
        self.session = session
    }

    func generate(messages: [ChatMessage], onUpdate: @MainActor (String) -> Void) async throws {
        guard let key = secrets.secret(Self.apiKeyName), !key.isEmpty else {
            throw ChatGenerationError.failed("Add your Anthropic API key in Settings (Command+,) to use this model.")
        }
        let (bytes, response) = try await session.bytes(for: request(messages: messages, key: key))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            var body = ""
            for try await line in bytes.lines { body += line }
            let error = (try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])?["error"] as? [String: Any]
            throw ChatGenerationError.failed(AnthropicStreamReader.message(
                for: error?["type"] as? String, detail: error?["message"] as? String ?? "HTTP \(status)"
            ))
        }
        var reader = AnthropicStreamReader()
        do {
            for try await line in bytes.lines {
                try Task.checkCancellation()
                guard line.hasPrefix("data:"),
                      let event = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as? [String: Any] else { continue }
                if try reader.read(event) { onUpdate(reader.text) }
            }
        } catch ChatGenerationError.refused {
            // A declined reply's partial text isn't an answer.
            onUpdate("")
            throw ChatGenerationError.refused
        }
        try Task.checkCancellation()
        guard !reader.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ChatGenerationError.emptyResponse }
    }

    private func request(messages: [ChatMessage], key: String) throws -> URLRequest {
        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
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
        if !model.contains("haiku") {
            request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
            body["fallbacks"] = "default"
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }
}
