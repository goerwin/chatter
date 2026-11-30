import SwiftUI

@main
struct ChatterApp: App {
    @State private var settings: ModelSettings
    @State private var chats: ChatsModel
    @StateObject private var updateChecker = UpdateChecker()

    init() {
        let settings = ModelSettings()
        _settings = State(initialValue: settings)
        _chats = State(initialValue: ChatsModel(
            storage: FileChatStorage.default, provider: SelectedModelProvider(settings: settings)
        ))
    }

    var body: some Scene {
        Window("Chatter", id: Self.windowID) {
            ChatsView(model: chats, settings: settings)
        }
        .defaultSize(width: 1000, height: 700)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates...", action: updateChecker.checkForUpdates)
                    .disabled(!updateChecker.canCheckForUpdates)
            }
            CommandGroup(replacing: .newItem) {
                NewChatButton(model: chats)
            }
        }
    }

    static let windowID = "main"
}

private struct NewChatButton: View {
    let model: ChatsModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("New Chat") {
            model.newChat()
            openWindow(id: ChatterApp.windowID)
        }
        .keyboardShortcut("n")
    }
}
