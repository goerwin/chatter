import Foundation

/// Makes the provider for a chat's model and effort. Providers are made per reply, so
/// changes in Settings apply to the next message.
@MainActor
enum ModelRouter {
    /// Makes a provider for a model, its effort and the chat's own instructions.
    typealias MakeProvider = @MainActor (ModelEntry, Effort?, String?) -> any AIProvider

    static func provider(
        for selection: ModelSelection, models: [ModelEntry], chatInstructions: String? = nil, make: MakeProvider
    ) -> any AIProvider {
        guard let entry = selection.entry(in: models) else { return NoModelProvider() }
        return make(entry, selection.effort(for: entry), chatInstructions)
    }

    /// The real providers.
    /// - Parameter instructions: your instructions from Settings, read for each reply.
    static func providers(
        secrets: any SecretStore,
        instructions: @escaping @MainActor () -> String?
    ) -> MakeProvider {
        { entry, effort, chatInstructions in
            let instructions = ChatInstructions.compose(custom: instructions(), chat: chatInstructions)
            return switch entry.source {
            case .claudeCode: ClaudeCodeProvider(model: entry.id, effort: effort, instructions: instructions)
            case .codex: CodexProvider(model: entry.id, effort: effort, instructions: instructions)
            case .appleIntelligence: FoundationModelsProvider(instructions: instructions)
            case .account(let account):
                switch account.kind {
                case .anthropic:
                    AnthropicAPIProvider(account: account, model: entry.id, effort: effort, instructions: instructions, secrets: secrets)
                case .openai:
                    OpenAIProvider(account: account, model: entry.id, effort: effort, instructions: instructions, secrets: secrets)
                case .openaiCompatible:
                    OpenAICompatibleProvider(account: account, model: entry.id, instructions: instructions, secrets: secrets)
                }
            }
        }
    }
}

/// Answers when no models are set up yet.
@MainActor
struct NoModelProvider: AIProvider {
    func generate(messages: [ChatMessage], onUpdate: @MainActor (String) -> Void) async throws {
        throw ChatGenerationError.needsSetup("Add a model in Settings › Models to start chatting.")
    }
}
