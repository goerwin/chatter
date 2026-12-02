import Foundation

/// The models a source offers, so you pick from real names instead of typing them.
@MainActor
enum ModelCatalog {
    struct Item: Equatable, Identifiable, Sendable {
        var id: String
        var name: String

        /// Every word of the search is in its name or ID, ignoring case and accents.
        func matches(_ search: String) -> Bool {
            search.split(whereSeparator: \.isWhitespace).allSatisfy { word in
                name.localizedStandardContains(word) || id.localizedStandardContains(word)
            }
        }
    }

    /// Claude Code can't list models. These names always mean the latest version;
    /// any exact model ID can be added too.
    static let claudeCodeAliases = [Item(id: "opus", name: "Opus"), Item(id: "sonnet", name: "Sonnet"), Item(id: "haiku", name: "Haiku")]

    /// The models your Codex login can use, as Codex lists them.
    static func codexModels(executableURL: URL? = nil) async throws -> [Item] {
        let server = try await CodexProvider.start(executableURL: executableURL)
        defer { server.close() }
        let list = try await server.request("model/list")
        return (list["data"] as? [[String: Any]] ?? []).compactMap { model in
            guard let id = model["id"] as? String else { return nil }
            return Item(id: id, name: model["displayName"] as? String ?? id)
        }
    }

    /// The models an account can use, as its `/v1/models` lists them.
    static func models(for account: Account, key: String?, session: URLSession = .shared) async throws -> [Item] {
        var request = APIRequest.make(account, path: "v1/models", key: key)
        if account.kind == .anthropic { request.url?.append(queryItems: [URLQueryItem(name: "limit", value: "100")]) }
        let body = try await APIRequest.body(APIRequest.send(request, with: session, account: account))
        let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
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
