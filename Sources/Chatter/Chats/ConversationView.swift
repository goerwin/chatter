import SwiftUI

/// Content column width, so long lines stay easy to read on wide windows.
private let readableWidth: CGFloat = 760

struct ConversationView: View {
    let model: ChatsModel
    let settings: ModelSettings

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
            Composer(model: model, settings: settings)
        }
    }
}

private struct MessageList: View {
    let chat: Chat
    let model: ChatsModel
    @State private var position = ScrollPosition(idType: ChatMessage.ID.self, edge: .bottom)
    @State private var followsReply = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ForEach(chat.messages.filter { $0.status != .queued }) { message in
                    MessageView(
                        message: message,
                        preparationMessage: model.preparationMessage,
                        onRetry: message.id == chat.messages.last?.id && model.canRetry ? { model.retry() } : nil
                    )
                }
            }
            .frame(maxWidth: readableWidth)
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
        .scrollPosition($position)
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.visibleRect.maxY >= geometry.contentSize.height + geometry.contentInsets.bottom - 24
        } action: { _, isAtBottom in
            followsReply = isAtBottom
        }
        // Follow a growing reply only while the reader is already at the bottom.
        .onChange(of: chat.messages.last?.content) {
            if followsReply { position.scrollTo(edge: .bottom) }
        }
        .onChange(of: chat.messages.count) {
            followsReply = true
            position.scrollTo(edge: .bottom)
        }
    }
}

private struct Composer: View {
    @Bindable var model: ChatsModel
    let settings: ModelSettings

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
            HStack(spacing: 8) {
                ModelPicker(settings: settings)
                Spacer(minLength: 0)
                sendButton
            }
        }
        .padding(.top, 10)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
        .frame(maxWidth: readableWidth)
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
    }

    @ViewBuilder
    private var sendButton: some View {
        Group {
            if model.isSelectedChatGenerating && !model.canSend {
                Button("Stop", systemImage: "stop.fill", action: model.stop)
                    .help("Stop the reply")
            } else {
                Button(model.isGenerating ? "Queue" : "Send", systemImage: "arrow.up") { model.send() }
                    .disabled(!model.canSend)
                    .help(model.isGenerating
                          ? "Queue until the reply finishes (Return). Chat > Send Now sends it right away."
                          : "Send (Return). New line: Shift+Return")
            }
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.circle)
        .labelStyle(.iconOnly)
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
        .background(.fill.tertiary, in: .rect(cornerRadius: 10))
    }
}
