/// The instructions a chat sends with every message, whatever the model: Chatter's own,
/// then yours from Settings (the `instructions` setting), then the chat's own.
enum ChatInstructions {
    /// Paths in backticks open exactly when clicked; in plain text, where one ends is a guess.
    static let builtIn = "Write file and folder paths inside backticks, like `~/Desktop/notes.md`, so they can be opened."

    static func compose(custom: String?, chat: String? = nil) -> String {
        ([builtIn] + [custom, chat].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
            .joined(separator: "\n\n")
    }
}
