/// The instructions every chat starts with, whatever the model: Chatter's own, then yours
/// from Settings (the `instructions` setting).
enum ChatInstructions {
    /// Paths in backticks open exactly when clicked; in plain text, where one ends is a guess.
    static let builtIn = "Write file and folder paths inside backticks, like `~/Desktop/notes.md`, so they can be opened."

    static func compose(custom: String?) -> String {
        let custom = custom?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return custom.isEmpty ? builtIn : builtIn + "\n\n" + custom
    }
}
