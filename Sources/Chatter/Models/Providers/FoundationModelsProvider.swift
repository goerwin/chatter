import Foundation
import FoundationModels

@MainActor
final class FoundationModelsProvider: AIProvider {
    private let instructions: String?

    init(instructions: String? = nil) {
        self.instructions = instructions
    }

    func generate(
        messages: [ChatMessage],
        onUpdate: @MainActor (String) -> Void
    ) async throws {
        if let reason = Self.unavailableReason { throw ChatGenerationError.failed(reason) }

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

    /// Why Apple Intelligence can't answer on this Mac, or nil when it's ready.
    static var unavailableReason: String? {
        switch SystemLanguageModel.default.availability {
        case .available: nil
        case .unavailable(.deviceNotEligible): "This Mac doesn't support Apple Intelligence."
        case .unavailable(.appleIntelligenceNotEnabled): "Turn on Apple Intelligence in System Settings."
        case .unavailable(.modelNotReady): "The Apple Intelligence model is still downloading. Try again shortly."
        case .unavailable(let reason): "Apple Intelligence is unavailable: \(String(describing: reason))"
        }
    }
}
