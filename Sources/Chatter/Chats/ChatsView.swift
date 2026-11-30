import SwiftUI

struct ChatsView: View {
    let model: ChatsModel
    let modelSettings: ModelSettings
    let settings: SettingsStore

    var body: some View {
        NavigationSplitView {
            ChatSidebar(model: model)
                .navigationSplitViewColumnWidth(min: 200, ideal: 250, max: 380)
        } detail: {
            switch settings.config.layout {
            case .studio:
                ConversationView(model: model, settings: modelSettings)
            case .inset:
                ConversationView(model: model, settings: modelSettings)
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
        .background(ThinScrollers(trigger: [AnyHashable(model.selectedChatID), AnyHashable(model.chats.count)]))
        .tint(settings.config.accentColor?.color)
        .frame(minWidth: 640, minHeight: 420)
        .alert("Settings weren't applied", isPresented: .constant(settings.error != nil)) {
            Button("Open Settings") {
                settings.dismissError()
                settings.open()
            }
            Button("OK", role: .cancel, action: settings.dismissError)
        } message: {
            Text(settings.error ?? "")
        }
    }
}
