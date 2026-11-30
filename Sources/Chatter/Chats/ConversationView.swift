import SwiftUI

/// Content column width, so long lines stay easy to read on wide windows.
private let readableWidth: CGFloat = 760
/// How far messages fade out above the composer, instead of being cut off.
private let composerFade: CGFloat = 28

struct ConversationView: View {
    let model: ChatsModel
    let models: [ModelEntry]
    let choice: ModelChoice
    let onManageModels: () -> Void

    var body: some View {
        Group {
            if let chat = model.selectedChat, chat.messages.contains(where: { $0.status != .queued }) {
                MessageList(chat: chat, model: model)
                    .id(chat.id)
            } else {
                Text("What can I help with?")
                    .font(.title)
                    .fontWeight(.medium)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Composer(model: model, models: models, choice: choice, onManageModels: onManageModels)
                .background(alignment: .top) {
                    // Messages fade into the background above the composer and never show around it.
                    VStack(spacing: 0) {
                        LinearGradient(colors: [Palette.conversation.opacity(0), Palette.conversation], startPoint: .top, endPoint: .bottom)
                            .frame(height: composerFade)
                        Palette.conversation
                    }
                    .padding(.top, -composerFade)
                    .allowsHitTesting(false)
                }
        }
        .background(Palette.conversation)
    }
}

private struct MessageList: View {
    let chat: Chat
    let model: ChatsModel
    @State private var position = ScrollPosition(idType: ChatMessage.ID.self)
    @State private var followsReply = true
    /// The message the keyboard is on, while the list has keyboard focus.
    @State private var keyboardMessageID: ChatMessage.ID?
    @Environment(\.pasteboard) private var pasteboard

    private var messages: [ChatMessage] { chat.messages.filter { $0.status != .queued } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(messages) { message in
                    MessageView(
                        message: message,
                        preparationMessage: model.preparationMessage,
                        isKeyboardFocused: keyboardMessageID == message.id,
                        onRetry: message.id == chat.messages.last?.id && model.canRetry ? { model.retry() } : nil
                    )
                }
            }
            .frame(maxWidth: readableWidth)
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
        .background {
            MessageKeyboard(
                onFocusChange: { focused in
                    keyboardMessageID = focused ? messages.last?.id : nil
                    if let keyboardMessageID { position.scrollTo(id: keyboardMessageID) }
                },
                onMove: { offset in
                    guard let current = messages.firstIndex(where: { $0.id == keyboardMessageID }) else { return }
                    let next = messages[min(messages.count - 1, max(0, current + offset))].id
                    keyboardMessageID = next
                    withAnimation { position.scrollTo(id: next) }
                },
                onCopy: { asMarkdown in
                    guard let message = messages.first(where: { $0.id == keyboardMessageID }) else { return }
                    MessageCopy.copy(message, asMarkdown: asMarkdown, to: pasteboard)
                }
            )
        }
        .scrollPosition($position)
        .scrollEdgeEffectStyle(.soft, for: .vertical)
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        // Stay at the bottom while content grows (a reply streaming in, or replies measuring
        // their height as the chat opens), unless you've scrolled up to read.
        .onScrollGeometryChange(for: ScrollGeometry.self, of: { $0 }) { old, new in
            if new.contentSize.height != old.contentSize.height {
                if followsReply { position.scrollTo(edge: .bottom) }
            } else {
                followsReply = new.visibleRect.maxY >= new.contentSize.height + new.contentInsets.bottom - 24
            }
        }
        .onChange(of: chat.messages.count) {
            followsReply = true
            position.scrollTo(edge: .bottom)
        }
    }
}

private struct Composer: View {
    @Bindable var model: ChatsModel
    let models: [ModelEntry]
    let choice: ModelChoice
    let onManageModels: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(model.queuedMessages) { message in
                QueuedMessageRow(text: message.content) { model.removeQueued(message.id) }
            }
            ComposerInput(text: $model.draft, focusRequest: model.selectedChatID, onSubmit: { model.send() })
                .overlay(alignment: .topLeading) {
                    if model.draft.isEmpty {
                        Text("Ask anything")
                            .font(.system(size: ReadingTextStyle.body.fontSize))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 6)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
            HStack(spacing: 4) {
                ModelPicker(models: models, choice: choice, onManage: onManageModels)
                if let entry = choice.selected(in: models), entry.source.supportsEffort {
                    EffortPicker(entry: entry, choice: choice)
                }
                Spacer(minLength: 0)
                sendButton
            }
        }
        .padding(.top, 10)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .background(Palette.surface, in: .rect(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(Palette.border) }
        .frame(maxWidth: readableWidth)
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
    }

    @ViewBuilder
    private var sendButton: some View {
        if model.isSelectedChatGenerating && !model.canSend {
            Button("Stop", action: model.stop)
                .buttonStyle(PillButtonStyle(kind: .stop))
                .help("Stop the reply")
        } else {
            Button(model.isGenerating ? "Queue" : "Send") { model.send() }
                .buttonStyle(PillButtonStyle(keyHint: "↩"))
                .disabled(!model.canSend || models.isEmpty)
                .help(model.isGenerating
                      ? "Queue until the reply finishes. Chat > Send Now sends it right away."
                      : "Send. Shift+Return adds a new line.")
        }
    }
}

private struct QueuedMessageRow: View {
    let text: String
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text("Queued")
                .font(.caption2.weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
            Text(verbatim: text)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Remove queued message", systemImage: "xmark", action: onRemove)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .controlSize(.small)
        }
        .font(.callout)
        .padding(.vertical, 5)
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .background(Palette.conversation, in: .rect(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.border) }
    }
}

