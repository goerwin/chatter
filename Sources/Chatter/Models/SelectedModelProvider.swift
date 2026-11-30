import Foundation

/// Answers with the model and effort chosen in the composer. Providers are made per
/// request, so changes in Settings apply to the next message.
@MainActor
final class SelectedModelProvider: AIProvider {
    typealias MakeProvider = @MainActor (ModelEntry, Effort?) -> any AIProvider

    private let choice: ModelChoice
    private let models: @MainActor () -> [ModelEntry]
    private let makeProvider: MakeProvider

    init(choice: ModelChoice, models: @escaping @MainActor () -> [ModelEntry], makeProvider: @escaping MakeProvider) {
        self.choice = choice
        self.models = models
        self.makeProvider = makeProvider
    }

    var preparationMessage: String { current?.preparationMessage ?? "Thinking…" }

    private var current: (any AIProvider)? {
        guard let entry = choice.selected(in: models()) else { return nil }
        return makeProvider(entry, choice.effort(for: entry))
    }

    func generate(messages: [ChatMessage], onUpdate: @MainActor (String) -> Void) async throws {
        guard let provider = current else {
            throw ChatGenerationError.failed("Add a model in Settings › Models to start chatting.")
        }
        try await provider.generate(messages: messages, onUpdate: onUpdate)
    }

    /// The real providers.
    static func providers(secrets: any SecretStore, localServerURL: @escaping @MainActor () -> URL) -> MakeProvider {
        { entry, effort in
            switch entry.source {
            case .claudeCode: ClaudeCodeProvider(model: entry.id, effort: effort)
            case .anthropicAPI: AnthropicAPIProvider(model: entry.id, effort: effort, secrets: secrets)
            case .appleIntelligence: FoundationModelsProvider()
            case .localServer: LocalServerProvider(baseURL: localServerURL(), model: entry.id)
            }
        }
    }
}
