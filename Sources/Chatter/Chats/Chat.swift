import Foundation

struct Chat: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let createdAt: Date
    var updatedAt: Date
    var messages: [ChatMessage]
    /// The unsent text in this chat's message box, kept when you switch chats or quit.
    var draft = ""

    init(createdAt: Date = .now) {
        id = UUID()
        self.createdAt = createdAt
        updatedAt = createdAt
        messages = []
    }

    /// The first line of the first message, which is what the sidebar shows.
    var title: String {
        let firstLine = messages.first { $0.role == .user }?.content
            .split(whereSeparator: \.isNewline)
            .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        return firstLine.map { String($0.trimmingCharacters(in: .whitespaces).prefix(80)) } ?? "New Chat"
    }
}
