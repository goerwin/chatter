import SwiftUI

struct ChatsView: View {
    let model: ChatsModel
    let settings: ModelSettings

    var body: some View {
        NavigationSplitView {
            ChatSidebar(model: model)
                .navigationSplitViewColumnWidth(min: 200, ideal: 250, max: 380)
        } detail: {
            ConversationView(model: model)
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        ModelPicker(settings: settings)
                    }
                }
        }
        .navigationTitle(model.selectedChat?.title ?? "New Chat")
        .frame(minWidth: 640, minHeight: 420)
    }
}
