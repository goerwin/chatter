import SwiftUI

@main
enum Main {
    static func main() {
        // `make docs`: prints the README's generated sections.
        if CommandLine.arguments.contains("--print-settings") {
            print(Config.settingsMarkdown, terminator: "")
        } else if CommandLine.arguments.contains("--print-shortcuts") {
            print(Command.markdown, terminator: "")
        } else {
            ChatterApp.main()
        }
    }
}

struct ChatterApp: App {
    @State private var modelSettings: ModelSettings
    @State private var chats: ChatsModel
    @State private var settings = SettingsStore()
    private let secrets: any SecretStore = KeychainSecretStore()
    @StateObject private var updateChecker = UpdateChecker()

    init() {
        _ = MenuShortcutPriority.install()
        _ = FocusCycle.installTabKeys()
        let modelSettings = ModelSettings()
        _modelSettings = State(initialValue: modelSettings)
        _chats = State(initialValue: ChatsModel(
            storage: FileChatStorage.default, provider: SelectedModelProvider(settings: modelSettings, secrets: secrets)
        ))
    }

    var body: some Scene {
        Window("Chatter", id: Self.windowID) {
            ChatsView(model: chats, modelSettings: modelSettings, settings: settings)
        }
        .defaultSize(width: 1000, height: 700)

        Settings {
            SettingsWindow(settings: settings, secrets: secrets)
        }
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates...", action: updateChecker.checkForUpdates)
                    .disabled(!updateChecker.canCheckForUpdates)
            }
            CommandGroup(replacing: .newItem) {
                NewChatButton(model: chats, shortcut: settings.config.keyboardShortcut(for: .newChat))
            }
            CommandGroup(before: .sidebar) {
                Button(Command.moveFocus.name) { FocusCycle.next(in: NSApp.keyWindow) }
                    .keyboardShortcut(settings.config.keyboardShortcut(for: .moveFocus))
                Divider()
            }
            CommandMenu("Chat") {
                Button(Command.previousChat.name) { chats.selectChat(offset: -1) }
                    .keyboardShortcut(settings.config.keyboardShortcut(for: .previousChat))
                Button(Command.nextChat.name) { chats.selectChat(offset: 1) }
                    .keyboardShortcut(settings.config.keyboardShortcut(for: .nextChat))
                Divider()
                Button(Command.sendNow.name) { chats.send(interrupting: true) }
                    .keyboardShortcut(settings.config.keyboardShortcut(for: .sendNow))
                    .disabled(!chats.canSend)
            }
        }
    }

    static let windowID = "main"
}

private struct NewChatButton: View {
    let model: ChatsModel
    let shortcut: KeyboardShortcut?
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(Command.newChat.name) {
            model.newChat()
            openWindow(id: ChatterApp.windowID)
        }
        .keyboardShortcut(shortcut)
    }
}
