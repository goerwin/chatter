import AppKit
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
    @State private var chats: ChatsModel
    @State private var settings: SettingsStore
    @State private var sidebar = NavigationSplitViewVisibility.all
    private let secrets: any SecretStore = KeychainSecretStore()
    @StateObject private var updateChecker = UpdateChecker()

    init() {
        _ = MenuShortcutPriority.install()
        _ = FocusCycle.installTabKeys()
        let choice = ModelChoice()
        let settings = SettingsStore()
        _settings = State(initialValue: settings)
        let make = ModelRouter.providers(secrets: secrets, localServerURL: { settings.config.localServerURL })
        let chats = ChatsModel(storage: FileChatStorage.default, lastSelection: choice.last) { selection in
            ModelRouter.provider(for: selection, models: settings.config.models, make: make)
        }
        chats.onSelectionChange = { choice.last = $0 }
        _chats = State(initialValue: chats)
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { chats.persist() }
        }
    }

    var body: some Scene {
        Window("Chatter", id: Self.windowID) {
            ChatsView(model: chats, settings: settings, sidebar: $sidebar)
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
                Button(Command.toggleSidebar.name) {
                    withAnimation { sidebar = sidebar == .detailOnly ? .all : .detailOnly }
                }
                .keyboardShortcut(settings.config.keyboardShortcut(for: .toggleSidebar))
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
