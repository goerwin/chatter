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

    /// The models this API key can use, newest first, as the API lists them.
    static func anthropicModels(key: String, session: URLSession = .shared) async throws -> [Item] {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/models?limit=100")!)
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        let (data, response) = try await session.data(for: request)
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            let error = json?["error"] as? [String: Any]
            throw ChatGenerationError.failed(AnthropicStreamReader.message(for: error?["type"] as? String, detail: error?["message"] as? String))
        }
        return (json?["data"] as? [[String: Any]] ?? []).compactMap { model in
            guard let id = model["id"] as? String else { return nil }
            return Item(id: id, name: model["display_name"] as? String ?? id)
        }
    }

    /// The models downloaded on a local server.
    static func localModels(baseURL: URL, session: URLSession = .shared) async throws -> [Item] {
        let (bytes, response) = try await LocalServerProvider.send(URLRequest(url: baseURL.appending(path: "v1/models")), with: session, baseURL: baseURL)
        var body = Data()
        for try await byte in bytes { body.append(byte) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw ChatGenerationError.failed("The local server at \(baseURL.absoluteString) didn't list its models.")
        }
        let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        return (json?["data"] as? [[String: Any]] ?? []).compactMap { ($0["id"] as? String).map { Item(id: $0, name: $0) } }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
