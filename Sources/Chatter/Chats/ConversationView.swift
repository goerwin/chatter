import SwiftUI

/// Content column width, so long lines stay easy to read on wide windows.
private let readableWidth: CGFloat = 760

struct ConversationView: View {
    let model: ChatsModel

    var body: some View {
        Group {
            if let chat = model.selectedChat, !chat.messages.isEmpty {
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
            Composer(model: model)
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
                ForEach(chat.messages) { message in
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

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            ComposerInput(text: $model.draft, focusRequest: model.selectedChatID, onSubmit: model.send)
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
            if model.isSelectedChatGenerating {
                Button("Stop", systemImage: "stop.fill", action: model.stop)
                    .help("Stop generating")
            } else {
                Button("Send", systemImage: "arrow.up", action: model.send)
                    .disabled(!model.canSend)
                    .help(model.isGenerating ? "Wait for the current reply to finish" : "Send (Return). New line: Shift+Return")
            }
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.circle)
        .labelStyle(.iconOnly)
        .controlSize(.large)
        .padding(.leading, 12)
        .padding([.vertical, .trailing], 8)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .frame(maxWidth: readableWidth)
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
    }
}
