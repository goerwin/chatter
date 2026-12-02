import SwiftUI

struct ChatsView: View {
    /// Shows or hides the chat list at once. The sliding animation made the whole
    /// conversation re-layout on every frame.
    static func toggle(_ sidebar: Binding<NavigationSplitViewVisibility>) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            sidebar.wrappedValue = sidebar.wrappedValue == .detailOnly ? .all : .detailOnly
        }
    }

    let model: ChatsModel
    let settings: SettingsStore
    /// Whether the chat list shows (View › Toggle Sidebar).
    var sidebar: Binding<NavigationSplitViewVisibility> = .constant(.all)
    @Environment(\.openSettings) private var openSettings

    private func conversation() -> ConversationView {
        ConversationView(model: model, models: settings.models) {
            settings.selectedTab = .models
            openSettings()
        }
    }

    var body: some View {
        NavigationSplitView(columnVisibility: sidebar) {
            ChatSidebar(model: model)
                .toolbar(removing: .sidebarToggle)
                .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 380)
        } detail: {
            switch settings.config.layout {
            case .studio:
                conversation()
            case .inset:
                conversation()
                    // Messages fade out at the card's top edge instead of being cut off.
                    .overlay(alignment: .top) {
                        LinearGradient(colors: [Palette.conversation, Palette.conversation.opacity(0)], startPoint: .top, endPoint: .bottom)
                            .frame(height: 28)
                            .allowsHitTesting(false)
                    }
                    .clipShape(.rect(cornerRadius: 14))
                    .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.border) }
                    // A margin on every side, so the card's border never meets the sidebar's
                    // or the title bar's.
                    .padding([.horizontal, .bottom], 10)
                    .padding(.top, 2)
                    .background(.windowBackground.secondary)
                    .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
            }
        }
        .navigationTitle(model.selectedChat?.title ?? "New Chat")
        .environment(\.readingStyle, .body(size: settings.machine.textSize))
        // The system's sidebar button (removed on the sidebar) slides it; this one is
        // instant, like ⌘B.
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button("Toggle Sidebar", systemImage: "sidebar.left") { Self.toggle(sidebar) }
                    .help("Toggle Sidebar")
            }
        }
        .background(ThinScrollers(trigger: [AnyHashable(model.selectedChatID), AnyHashable(model.chats.count)]))
        .accentStyle(settings.config)
        .frame(minWidth: 640, minHeight: 420)
        .alert("Settings weren't applied", isPresented: .constant(settings.error != nil)) {
            Button("Open Settings File") {
                settings.dismissError()
                settings.open()
            }
            Button("OK", role: .cancel, action: settings.dismissError)
        } message: {
            Text(settings.error ?? "")
        }
    }
}
