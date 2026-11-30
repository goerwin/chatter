import Foundation

/// A message another app sends to Chatter (`Chatter send`).
struct ChatRequest: Codable, Equatable, Sendable {
    var message: String
    /// The chat to send it to, by name. Nil, or no chat with that name: a new chat with it.
    var chat: String?
    /// The chat's own instructions, for a new or replaced chat.
    var instructions: String?
    /// Clears the named chat's messages and instructions first.
    var replace = false
    /// The model and effort to use. Nil: Settings' default for a new or replaced chat;
    /// an existing chat keeps its own.
    var model: ModelSelection?
}
