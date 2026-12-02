import Foundation

struct ChatMessage: Codable, Equatable, Identifiable, Sendable {
    enum Role: String, Codable, Sendable { case user, assistant }
    /// `queued` marks a user message waiting for the current reply to finish.
    enum Status: String, Codable, Sendable { case complete, queued, generating, stopped, failed }

    let id: UUID
    let role: Role
    var content: String
    /// Text files sent with the message. Nil when there are none.
    var attachments: [Attachment]?
    var status: Status
    var error: String?
    /// Where `error` can be fixed, if it's somewhere in the app.
    var errorFix: ErrorFix?

    enum ErrorFix: String, Codable, Sendable {
        /// Settings › Models: a missing or wrong key, address or model.
        case modelSettings
    }

    init(role: Role, content: String, attachments: [Attachment] = [], status: Status = .complete) {
        id = UUID()
        self.role = role
        self.content = content
        self.attachments = attachments.isEmpty ? nil : attachments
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
