import SwiftUI

struct ChatSidebar: View {
    @Bindable var model: ChatsModel

    var body: some View {
        List(selection: $model.selectedChatID) {
            ForEach(model.chats) { chat in
                HStack(spacing: 6) {
                    Text(chat.title)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                    if model.generatingChatID == chat.id {
                        ProgressView()
                            .controlSize(.mini)
                            .accessibilityLabel("Replying")
                    }
                }
                .tag(chat.id)
                .contextMenu {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        model.delete(chat.id)
                    }
                }
            }
        }
        .onDeleteCommand {
            if let id = model.selectedChatID { model.delete(id) }
        }
        .overlay {
            if model.chats.isEmpty {
                Text("No chats yet")
                    .foregroundStyle(.secondary)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let error = model.storageError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding()
            }
        }
        .toolbar {
            ToolbarItem {
                Button("New Chat", systemImage: "square.and.pencil", action: model.newChat)
                    .help("New Chat (⌘N)")
            }
        }
    }
}
