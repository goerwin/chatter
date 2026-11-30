import Foundation
import FoundationModels

@MainActor
final class FoundationModelsProvider: AIProvider {
    private let instructions: String?

    init(instructions: String? = nil) {
        self.instructions = instructions
    }

    var preparationMessage: String { "Thinking with Apple Intelligence…" }

    func generate(
        messages: [ChatMessage],
        onUpdate: @MainActor (String) -> Void
    ) async throws {
        guard case .available = SystemLanguageModel.default.availability else {
            throw availabilityError()
        }

        let messages = ChatMessage.context(messages)
        guard let prompt = messages.last, prompt.role == .user else { throw ChatGenerationError.emptyResponse }
        let history: [Transcript.Entry] = messages.dropLast().map { message in
            let segments: [Transcript.Segment] = [.text(.init(content: message.content))]
            return switch message.role {
            case .user: .prompt(.init(segments: segments))
            case .assistant: .response(.init(assetIDs: [], segments: segments))
            }
        }
        let instructions: [Transcript.Entry] = self.instructions.map {
            [.instructions(.init(segments: [.text(.init(content: $0))], toolDefinitions: []))]
        } ?? []
        let session = LanguageModelSession(transcript: Transcript(entries: instructions + history))

        do {
            for try await snapshot in session.streamResponse(to: prompt.content) {
                try Task.checkCancellation()
                onUpdate(snapshot.content)
            }
        } catch LanguageModelSession.GenerationError.exceededContextWindowSize {
            throw ChatGenerationError.contextLimit
        }
    }

    private func availabilityError() -> LocalizedError {
        switch SystemLanguageModel.default.availability {
        case .available:
            return ProviderError.unavailable("Apple Intelligence is unavailable right now.")
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible:
                return ProviderError.unavailable("This Mac does not support Apple Intelligence.")
            case .appleIntelligenceNotEnabled:
                return ProviderError.unavailable("Turn on Apple Intelligence in System Settings, then try again.")
            case .modelNotReady:
                return ProviderError.unavailable("The Apple Intelligence model is still downloading. Try again shortly.")
            @unknown default:
                return ProviderError.unavailable("Apple Intelligence is unavailable: \(String(describing: reason))")
            }
        }
    }
}

private enum ProviderError: LocalizedError {
    case unavailable(String)

    var errorDescription: String? {
        switch self {
        case .unavailable(let message): message
        }
    }
}
