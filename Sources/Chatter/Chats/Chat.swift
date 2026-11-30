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

    private enum CodingKeys: String, CodingKey { case id, createdAt, updatedAt, messages, draft }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        updatedAt = try values.decode(Date.self, forKey: .updatedAt)
        messages = try values.decode([ChatMessage].self, forKey: .messages)
        draft = try values.decodeIfPresent(String.self, forKey: .draft) ?? ""
    }

    /// The first line of the first message, which is what the sidebar shows.
    var title: String {
        let firstLine = messages.first { $0.role == .user }?.content
            .split(whereSeparator: \.isNewline)
            .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        return firstLine.map { String($0.trimmingCharacters(in: .whitespaces).prefix(80)) } ?? "New Chat"
    }
}
