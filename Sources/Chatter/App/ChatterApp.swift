import AppKit
import SwiftUI

@main
enum Main {
    static func main() {
        if CommandLine.arguments.dropFirst().first == "send" {
            SendCommand.run(Array(CommandLine.arguments.dropFirst(2)))
        // `make docs`: prints the README's generated sections.
        } else if CommandLine.arguments.contains("--print-settings") {
            print(Config.settingsMarkdown, terminator: "")
        } else if CommandLine.arguments.contains("--print-shortcuts") {
            print(Command.markdown, terminator: "")
        } else {
            ChatterApp.main()
        }
    }
}

struct ChatterApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var chats: ChatsModel
    @State private var settings: SettingsStore
    @State private var toaster: Toaster
    @State private var sidebar = NavigationSplitViewVisibility.all
    private let secrets: any SecretStore = KeychainSecretStore()
    @StateObject private var updateChecker = UpdateChecker()

    init() {
        _ = MenuShortcutPriority.install()
        _ = FocusCycle.installTabKeys()
        let lastUsed = LastUsed()
        let settings = SettingsStore()
        _settings = State(initialValue: settings)
        _ = ExtraShortcuts.install { settings.config }
        let make = ModelRouter.providers(secrets: secrets, instructions: { settings.config.instructions })
        let chats = ChatsModel(storage: FileChatStorage.default, lastSelection: lastUsed.selection, openChatID: lastUsed.openChat,
            defaultSelection: { settings.config.defaultSelection(in: settings.models) }
        ) { selection, instructions in
            ModelRouter.provider(for: selection, models: settings.models, chatInstructions: instructions, make: make)
        }
        chats.onSelectionChange = { lastUsed.selection = $0 }
        chats.onOpenChatChange = { lastUsed.openChat = $0 }
        let toaster = Toaster()
        _toaster = State(initialValue: toaster)
        _ = CopyLastReply.install(model: chats, toaster: toaster)
        RequestInbox.onRequest = { request in
            chats.receive(request)
            NSApp.activate()
            ChatterApp.showWindow()
        }
        _chats = State(initialValue: chats)
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { chats.save() }
        }
    }

    var body: some Scene {
        Window("Chatter", id: Self.windowID) {
            ChatsView(model: chats, settings: settings, sidebar: $sidebar)
                .toasts(toaster)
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
                Button(Command.toggleSidebar.name) { ChatsView.toggle($sidebar) }
                .keyboardShortcut(settings.config.keyboardShortcut(for: .toggleSidebar))
                Divider()
                Button(Command.zoomIn.name) { settings.machine.zoom(bigger: true) }
                    .keyboardShortcut(settings.config.keyboardShortcut(for: .zoomIn))
                    .disabled(!settings.machine.canZoomIn)
                Button(Command.zoomOut.name) { settings.machine.zoom(bigger: false) }
                    .keyboardShortcut(settings.config.keyboardShortcut(for: .zoomOut))
                    .disabled(!settings.machine.canZoomOut)
                Button(Command.actualSize.name) { settings.machine.resetZoom() }
                    .keyboardShortcut(settings.config.keyboardShortcut(for: .actualSize))
                    .disabled(settings.machine.textSize == ReadingTextStyle.defaultSize)
                Divider()
            }
            CommandMenu("Chat") {
                Button(Command.previousChat.name) { chats.selectChat(offset: -1) }
                    .keyboardShortcut(settings.config.keyboardShortcut(for: .previousChat))
                Button(Command.nextChat.name) { chats.selectChat(offset: 1) }
                    .keyboardShortcut(settings.config.keyboardShortcut(for: .nextChat))
                Divider()
                ForEach(1...9, id: \.self) { place in
                    Button(Command.openChat(place).name) { chats.openChat(at: place) }
                        .keyboardShortcut(settings.config.keyboardShortcut(for: .openChat(place)))
                        .disabled(chats.chats.count < place)
                }
                Divider()
                Button(Command.sendNow.name) { chats.send(interrupting: true) }
                    .keyboardShortcut(settings.config.keyboardShortcut(for: .sendNow))
                    .disabled(!chats.canSend)
            }
        }
    }

    static let windowID = "main"

    /// Brings the chat window to the front, reopening it if you closed it.
    @MainActor
    static func showWindow() {
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue == windowID }) {
            window.makeKeyAndOrderFront(nil)
        } else {
            openMainWindow?()
        }
    }

    /// SwiftUI's way to open the window, kept from the menu (see `NewChatButton`).
    @MainActor static var openMainWindow: (() -> Void)?
}

private struct NewChatButton: View {
    let model: ChatsModel
    let shortcut: KeyboardShortcut?
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let _ = ChatterApp.openMainWindow = { [openWindow] in openWindow(id: ChatterApp.windowID) }
        Button(Command.newChat.name) {
            model.newChat()
            openWindow(id: ChatterApp.windowID)
        }
        .keyboardShortcut(shortcut)
    }
}
