/// A chat as one prompt, for tools that take a single message (Claude Code and Codex).
enum TranscriptPrompt {
    static let system = """
    You are a helpful assistant in Chatter, a chat app. Use Markdown when it helps. \
    When earlier messages are included, they are this chat so far: continue it and reply to the last message. \
    Search the web only when the answer depends on recent or specific facts you don't know.
    """

    /// The system prompt followed by your instructions.
    static func system(with instructions: String?) -> String {
        [system, instructions].compactMap { $0 }.joined(separator: "\n\n")
    }

    /// Earlier turns first, then the last message.
    static func text(for messages: [ChatMessage]) -> String {
        let messages = ChatMessage.context(messages)
        guard let last = messages.last else { return "" }
        let history = messages.dropLast().map { "<\($0.role.rawValue)>\n\($0.content)\n</\($0.role.rawValue)>" }
        guard !history.isEmpty else { return last.content }
        return "<earlier_messages>\n\(history.joined(separator: "\n"))\n</earlier_messages>\n\n\(last.content)"
    }
}
