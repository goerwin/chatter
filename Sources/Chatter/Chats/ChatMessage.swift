import Foundation

struct ChatMessage: Codable, Equatable, Identifiable, Sendable {
    enum Role: String, Codable, Sendable { case user, assistant }
    /// `queued` marks a user message waiting for the current reply to finish.
    enum Status: String, Codable, Sendable { case complete, queued, generating, stopped, failed }

    let id: UUID
    let role: Role
    var content: String
    var status: Status
    var error: String?
    /// Where `error` can be fixed, if it's somewhere in the app.
    var errorFix: ErrorFix?

    enum ErrorFix: String, Codable, Sendable {
        /// Settings › Models: a missing or wrong key, address or model.
        case modelSettings
    }

    init(role: Role, content: String, status: Status = .complete) {
        id = UUID()
        self.role = role
        self.content = content
        self.status = status
    }

    /// Drops empty messages and merges consecutive messages from the same role,
    /// since models expect alternating turns.
    static func context(_ messages: [ChatMessage]) -> [ChatMessage] {
        var result: [ChatMessage] = []
        for message in messages where !message.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if result.last?.role == message.role {
                result[result.count - 1].content += "\n\n" + message.content
            } else {
                result.append(message)
            }
        }
        return result
    }
}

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
