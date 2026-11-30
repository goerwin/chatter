import Foundation

/// The models a source offers, so you pick from real names instead of typing them.
@MainActor
enum ModelCatalog {
    struct Item: Equatable, Identifiable, Sendable {
        var id: String
        var name: String
    }

    /// Claude Code can't list models. These names always mean the latest version;
    /// any exact model ID can be added too.
    static let claudeCodeAliases = [Item(id: "opus", name: "Opus"), Item(id: "sonnet", name: "Sonnet"), Item(id: "haiku", name: "Haiku")]

    /// The models an account can use, as its `/v1/models` lists them.
    static func models(for account: Account, key: String?, session: URLSession = .shared) async throws -> [Item] {
        var request = URLRequest(url: account.url.appending(path: "v1/models"))
        if account.kind == .anthropic {
            request.url?.append(queryItems: [URLQueryItem(name: "limit", value: "100")])
            request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        }
        account.authorize(&request, key: key)
        let (bytes, response) = try await APIRequest.send(request, with: session, account: account)
        let body = try await APIRequest.body(bytes)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        guard status == 200 else {
            if account.kind == .anthropic {
                let error = json?["error"] as? [String: Any]
                throw ChatGenerationError.failed(AnthropicStreamReader.message(for: error?["type"] as? String, detail: error?["message"] as? String))
            }
            throw ChatGenerationError.failed(APIRequest.openAIError(in: body, status: status, account: account))
        }
        let items = (json?["data"] as? [[String: Any]] ?? []).compactMap { model -> Item? in
            guard let id = model["id"] as? String else { return nil }
            return Item(id: id, name: model["display_name"] as? String ?? id)
        }
        switch account.kind {
        // Newest first, as the API lists them.
        case .anthropic: return items
        case .openai: return items.filter { isChatModel($0.id) }.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
        case .openaiCompatible: return items.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
        }
    }

    /// OpenAI lists every model, including ones that can't chat.
    private static func isChatModel(_ id: String) -> Bool {
        let other = ["embedding", "tts", "whisper", "transcribe", "dall-e", "image", "moderation", "audio", "realtime", "search", "sora", "davinci", "babbage"]
        return !other.contains { id.contains($0) }
    }
}
