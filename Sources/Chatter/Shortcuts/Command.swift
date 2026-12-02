/// A menu command with a shortcut the config file can change. This is the only list of
/// them, so the menus, the config's checks and the README's table (`make docs`) agree.
enum Command: CaseIterable, Hashable, Sendable {
    case newChat, previousChat, nextChat, sendNow, toggleSidebar, zoomIn, zoomOut, actualSize
    /// Opens the chat at this place in the sidebar, 1 to 9.
    case openChat(Int)

    static let allCases: [Command] = [.newChat, .previousChat, .nextChat] + (1...9).map(Command.openChat)
        + [.sendNow, .toggleSidebar, .zoomIn, .zoomOut, .actualSize]

    /// The name the config file uses: "Menu: Item".
    var title: String { "\(menu): \(name)" }

    var menu: String {
        switch self {
        case .newChat: "File"
        case .previousChat, .nextChat, .openChat, .sendNow: "Chat"
        case .toggleSidebar, .zoomIn, .zoomOut, .actualSize: "View"
        }
    }

    var name: String {
        switch self {
        case .newChat: "New Chat"
        case .previousChat: "Previous Chat"
        case .nextChat: "Next Chat"
        case .openChat(let place): "Chat \(place)"
        case .sendNow: "Send Now"
        case .toggleSidebar: "Toggle Sidebar"
        case .zoomIn: "Zoom In"
        case .zoomOut: "Zoom Out"
        case .actualSize: "Actual Size"
        }
    }

    var summary: String {
        switch self {
        case .newChat: "Starts a new chat."
        case .previousChat: "Selects the chat above in the sidebar."
        case .nextChat: "Selects the chat below in the sidebar."
        case .openChat(let place): place == 1 ? "Opens the first chat in the sidebar." : "Opens chat \(place) in the sidebar."
        case .sendNow: "Stops the reply being written and sends your message right away."
        case .toggleSidebar: "Shows or hides the chat list."
        case .zoomIn: "Makes the messages' text bigger, on this Mac."
        case .zoomOut: "Makes the messages' text smaller, on this Mac."
        case .actualSize: "Puts the messages' text back to its normal size."
        }
    }

    var defaultShortcut: Shortcut {
        switch self {
        case .newChat: Shortcut(key: "n", modifiers: [.command])
        case .previousChat: Shortcut(key: "h", modifiers: [.option])
        case .nextChat: Shortcut(key: "l", modifiers: [.option])
        case .openChat(let place): Shortcut(key: String(place), modifiers: [.command])
        case .sendNow: Shortcut(key: "\r", modifiers: [.command])
        case .toggleSidebar: Shortcut(key: "b", modifiers: [.command])
        case .zoomIn: Shortcut(key: "=", modifiers: [.command])
        case .zoomOut: Shortcut(key: "-", modifiers: [.command])
        case .actualSize: Shortcut(key: "0", modifiers: [.command])
        }
    }

    /// The README's shortcuts table.
    static var markdown: String {
        let rows = allCases.map { "| \($0.title) | `\($0.defaultShortcut.text)` | \($0.summary) |" }
        return (["| Command | Default | What it does |", "| --- | --- | --- |"] + rows).joined(separator: "\n") + "\n"
    }
}
