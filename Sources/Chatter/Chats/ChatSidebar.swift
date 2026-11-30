import SwiftUI

struct ChatSidebar: View {
    @Bindable var model: ChatsModel
    /// The chat being renamed in place.
    @State private var renamingID: Chat.ID?

    var body: some View {
        List(selection: $model.selectedChatID) {
            ForEach(model.chats) { chat in
                ChatRow(
                    chat: chat,
                    isReplying: model.generatingChatID == chat.id,
                    isRenaming: renamingID == chat.id,
                    onRename: { name in
                        if let name { model.rename(chat.id, to: name) }
                        renamingID = nil
                    },
                    onStartRename: { renamingID = chat.id },
                    onDelete: { model.delete(chat.id) }
                )
                .tag(chat.id)
                .contextMenu {
                    Button("Rename…", systemImage: "pencil") { renamingID = chat.id }
                    Divider()
                    Button("Delete", systemImage: "trash", role: .destructive) { model.delete(chat.id) }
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

/// One chat in the sidebar: a hover background, the full title as a tooltip when it's cut
/// off, a delete button on hover, and renaming in place.
private struct ChatRow: View {
    let chat: Chat
    let isReplying: Bool
    let isRenaming: Bool
    /// The new name, or nil to cancel.
    let onRename: (String?) -> Void
    let onStartRename: () -> Void
    let onDelete: () -> Void
    @State private var isHovered = false
    @State private var isTruncated = false
    @State private var newName = ""
    @FocusState private var isEditing: Bool

    var body: some View {
        HStack(spacing: 6) {
            if isRenaming {
                TextField("Chat name", text: $newName, prompt: Text(chat.title))
                    .textFieldStyle(.plain)
                    .focused($isEditing)
                    .onSubmit { onRename(newName) }
                    .onExitCommand { onRename(nil) }
                    .onChange(of: isEditing) { if !isEditing { onRename(newName) } }
                    .onAppear {
                        newName = chat.name ?? chat.title
                        isEditing = true
                    }
            } else {
                Text(chat.title)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                        isTruncated = Self.width(of: chat.title) > width + 0.5
                    }
                    .help(isTruncated ? chat.title : "")
            }
            if isReplying {
                ProgressView()
                    .controlSize(.mini)
                    .accessibilityLabel("Replying")
            }
            if isHovered && !isRenaming {
                Button("Delete Chat", systemImage: "trash", action: onDelete)
                    .labelStyle(.iconOnly)
                    .buttonStyle(SidebarIconButtonStyle())
                    .pointerStyle(.link)
                    .help("Delete Chat")
            }
        }
        .frame(minHeight: 22)
        .padding(.horizontal, 4)
        .background(isHovered && !isRenaming ? Palette.surface : .clear, in: .rect(cornerRadius: 6))
        .padding(.horizontal, -4)
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .accessibilityAction(named: "Rename", onStartRename)
        .accessibilityAction(named: "Delete", onDelete)
    }

    /// How wide the title is on one line, to know when it's cut off.
    private static func width(of title: String) -> CGFloat {
        (title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: NSFont.systemFontSize)]).width
    }
}

private struct SidebarIconButtonStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(isHovered ? .primary : .secondary)
            .frame(width: 22, height: 22)
            .background(Color.primary.opacity(configuration.isPressed ? 0.16 : isHovered ? 0.09 : 0), in: .rect(cornerRadius: 6))
            .contentShape(.rect(cornerRadius: 6))
            .onHover { isHovered = $0 }
    }
}
