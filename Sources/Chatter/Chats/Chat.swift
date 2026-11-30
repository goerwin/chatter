import Foundation

struct Chat: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let createdAt: Date
    var updatedAt: Date
    var messages: [ChatMessage]
    /// The unsent text in this chat's message box, kept when you switch chats or quit.
    var draft = ""
    /// A name you gave the chat. Nil: the first line of its first message.
    var name: String?
    /// The chat's model and effort. Nil: the one you used last.
    var model: ModelSelection?
    /// Sent to the model with every message of this chat, after the general instructions.
    /// Set when another app starts the chat (`Chatter send --instructions`).
    var instructions: String?

    init(createdAt: Date = .now) {
        id = UUID()
        self.createdAt = createdAt
        updatedAt = createdAt
        messages = []
    }

    /// What the sidebar shows: your name for the chat, or the first line of its first message.
    var title: String {
        if let name { return name }
        let firstLine = messages.first { $0.role == .user }?.content
            .split(whereSeparator: \.isNewline)
            .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        return firstLine.map { String($0.trimmingCharacters(in: .whitespaces).prefix(80)) } ?? "New Chat"
    }
}
