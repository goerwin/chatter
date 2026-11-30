import AppKit
import SwiftUI

struct ChatSidebar: View {
    @Bindable var model: ChatsModel
    /// The chat being renamed in place.
    @State private var renamingID: Chat.ID?
    @State private var hoveredID: Chat.ID?

    var body: some View {
        List(selection: $model.selectedChatID) {
            ForEach(model.chats) { chat in
                ChatRow(
                    chat: chat,
                    isHovered: hoveredID == chat.id,
                    isReplying: model.generatingChatID == chat.id,
                    isRenaming: renamingID == chat.id,
                    onRename: { name in
                        if let name { model.rename(chat.id, to: name) }
                        renamingID = nil
                    },
                    onStartRename: { renamingID = chat.id },
                    onDelete: { confirmDelete(chat) }
                )
                .tag(chat.id)
                .listRowBackground(
                    // Hover matches the selection's shape: the full row, inset like it.
                    RoundedRectangle(cornerRadius: 8)
                        .fill(hoveredID == chat.id && renamingID != chat.id ? Palette.surface : .clear)
                        .padding(.horizontal, 10)
                )
                .onHover { hovering in
                    if hovering { hoveredID = chat.id } else if hoveredID == chat.id { hoveredID = nil }
                }
                .contextMenu {
                    Button("Rename…", systemImage: "pencil") { renamingID = chat.id }
                    Divider()
                    Button("Delete…", systemImage: "trash", role: .destructive) { confirmDelete(chat) }
                }
            }
        }
        .background(RowSpacing(height: 6))
        .onDeleteCommand {
            if let chat = model.selectedChat { confirmDelete(chat) }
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

extension ChatSidebar {
    /// Asks before deleting, like Finder: ⌘D deletes, and Return or Escape cancels.
    private func confirmDelete(_ chat: Chat) {
        let alert = DeleteConfirmation.alert(for: chat.title)
        guard let window = NSApp.keyWindow else { return }
        alert.beginSheetModal(for: window) { response in
            if response == .alertFirstButtonReturn { model.delete(chat.id) }
        }
    }
}

enum DeleteConfirmation {
    @MainActor
    static func alert(for title: String) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Delete \u{201C}\(title)\u{201D}?"
        alert.informativeText = "This chat will be deleted immediately. You can't undo this action."
        let delete = alert.addButton(withTitle: "Delete")
        delete.hasDestructiveAction = true
        delete.keyEquivalent = "d"
        delete.keyEquivalentModifierMask = .command
        let cancel = alert.addButton(withTitle: "Cancel")
        // Return cancels too, so a stray Return never deletes.
        cancel.keyEquivalent = "\r"
        return alert
    }
}

/// One chat in the sidebar: a hover background, the full title as a tooltip when it's cut
/// off, a delete button on hover, and renaming in place.
private struct ChatRow: View {
    let chat: Chat
    let isHovered: Bool
    let isReplying: Bool
    let isRenaming: Bool
    /// The new name, or nil to cancel.
    let onRename: (String?) -> Void
    let onStartRename: () -> Void
    let onDelete: () -> Void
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
        .padding(.vertical, 5)
        .contentShape(.rect)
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

/// Space between the sidebar's rows, so the selection and hover highlights don't touch.
/// The list is a table underneath; SwiftUI has no setting for this.
private struct RowSpacing: NSViewRepresentable {
    let height: CGFloat

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async { [weak view] in
            guard let table = view?.window?.contentView?.firstDescendant(where: { $0 is NSTableView }) as? NSTableView,
                  table.intercellSpacing.height != height else { return }
            table.intercellSpacing = NSSize(width: table.intercellSpacing.width, height: height)
        }
    }
}
