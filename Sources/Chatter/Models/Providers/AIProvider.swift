import Foundation

@MainActor
protocol AIProvider {
    /// Streams the whole reply so far to `onUpdate` each time it grows.
    func generate(messages: [ChatMessage], onUpdate: @MainActor (String) -> Void) async throws
}

/// Why a reply failed, as the chat shows it.
enum ChatGenerationError: LocalizedError {
    case contextLimit, emptyResponse, refused, failed(String)
    /// Fixed in Settings › Models, like a missing API key.
    case needsSetup(String)

    var fix: ChatMessage.ErrorFix? {
        if case .needsSetup = self { .modelSettings } else { nil }
    }

    var errorDescription: String? {
        switch self {
        case .contextLimit: "This chat has reached the model's context limit. Start a new chat to continue."
        case .emptyResponse: "The model returned an empty reply. Try again."
        case .refused: "Claude declined to answer this. Try rephrasing it, or choose another model."
        case .failed(let message), .needsSetup(let message): message
        }
    }
}
