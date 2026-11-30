/// Routes each request to the model currently chosen in `ModelSettings`.
@MainActor
final class SelectedModelProvider: AIProvider {
    private let settings: ModelSettings
    private let providers: [AIModel: any AIProvider]

    var preparationMessage: String { provider.preparationMessage }

    private var provider: any AIProvider { providers[settings.selectedModel]! }

    init(settings: ModelSettings, providers: [AIModel: any AIProvider]) {
        self.settings = settings
        self.providers = providers
    }

    convenience init(settings: ModelSettings, secrets: any SecretStore) {
        self.init(settings: settings, providers: [
            .gemma4E4B: LlamaCPPProvider(),
            .appleIntelligence: FoundationModelsProvider(),
            .claudeCodeOpus: ClaudeCodeProvider(model: "opus"),
            .claudeCodeSonnet: ClaudeCodeProvider(model: "sonnet"),
            .claudeCodeHaiku: ClaudeCodeProvider(model: "haiku"),
            .claudeOpus: AnthropicAPIProvider(model: "claude-opus-5-5", secrets: secrets),
            .claudeSonnet: AnthropicAPIProvider(model: "claude-sonnet-5-5", secrets: secrets),
            .claudeHaiku: AnthropicAPIProvider(model: "claude-haiku-5-5", secrets: secrets),
        ])
    }

    func generate(messages: [ChatMessage], onUpdate: @MainActor (String) -> Void) async throws {
        try await provider.generate(messages: messages, onUpdate: onUpdate)
    }
}
