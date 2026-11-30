/// A menu command with a shortcut the config file can change. This is the only list of
/// them, so the menus, the config's checks and the README's table (`make docs`) agree.
enum Command: CaseIterable, Sendable {
    case newChat, previousChat, nextChat, sendNow, moveFocus

    /// The name the config file uses: "Menu: Item".
    var title: String { "\(menu): \(name)" }

    var menu: String {
        switch self {
        case .newChat: "File"
        case .previousChat, .nextChat, .sendNow: "Chat"
        case .moveFocus: "View"
        }
    }

    var name: String {
        switch self {
        case .newChat: "New Chat"
        case .previousChat: "Previous Chat"
        case .nextChat: "Next Chat"
        case .sendNow: "Send Now"
        case .moveFocus: "Move Focus"
        }
    }

    var summary: String {
        switch self {
        case .newChat: "Starts a new chat."
        case .previousChat: "Selects the chat above in the sidebar."
        case .nextChat: "Selects the chat below in the sidebar."
        case .sendNow: "Stops the reply being written and sends your message right away."
        case .moveFocus: "Moves the keyboard to the next area, like Tab: the message box, the model picker, the messages and the chat list. On a message, Up and Down move, C copies it and Shift+C copies its Markdown."
        }
    }

    var defaultShortcut: Shortcut {
        switch self {
        case .newChat: Shortcut(key: "n", modifiers: [.command])
        case .previousChat: Shortcut(key: "h", modifiers: [.option])
        case .nextChat: Shortcut(key: "l", modifiers: [.option])
        case .sendNow: Shortcut(key: "\r", modifiers: [.command])
        case .moveFocus: Shortcut(key: "\t", modifiers: [.option])
        }
    }

    /// The README's shortcuts table.
    static var markdown: String {
        let rows = allCases.map { "| \($0.title) | `\($0.defaultShortcut.text)` | \($0.summary) |" }
        return (["| Command | Default | What it does |", "| --- | --- | --- |"] + rows).joined(separator: "\n") + "\n"
    }
}
