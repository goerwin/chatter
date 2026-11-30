import Foundation

/// A model on a local server with an OpenAI-compatible API, like Ollama or LM Studio.
/// Replies stream.
@MainActor
final class LocalServerProvider: AIProvider {
    private let baseURL: URL
    private let model: String
    private let instructions: String?
    private let session: URLSession

    var preparationMessage: String { "Loading \(model)…" }

    init(baseURL: URL, model: String, instructions: String? = nil, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.model = model
        self.instructions = instructions
        self.session = session
    }

    func generate(messages: [ChatMessage], onUpdate: @MainActor (String) -> Void) async throws {
        var request = URLRequest(url: baseURL.appending(path: "v1/chat/completions"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": model,
            "stream": true,
            "messages": (instructions.map { [["role": "system", "content": $0]] } ?? [])
                + ChatMessage.context(messages).map { ["role": $0.role.rawValue, "content": $0.content] },
        ] as [String: Any])
        let (bytes, response) = try await Self.send(request, with: session, baseURL: baseURL)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            var body = ""
            for try await line in bytes.lines { body += line }
            let error = (try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])?["error"]
            let detail = (error as? [String: Any])?["message"] as? String ?? error as? String ?? "HTTP \(status)"
            throw ChatGenerationError.failed("The local server couldn't answer: \(detail)")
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

    /// Sends a request, explaining a server that isn't running.
    static func send(_ request: URLRequest, with session: URLSession, baseURL: URL) async throws -> (URLSession.AsyncBytes, URLResponse) {
        do {
            return try await session.bytes(for: request)
        } catch let error as URLError where [.cannotConnectToHost, .cannotFindHost, .networkConnectionLost, .timedOut].contains(error.code) {
            throw ChatGenerationError.failed("Nothing is answering at \(baseURL.absoluteString). Start Ollama or LM Studio, or check the address in Settings › Models.")
        }
    }
}
