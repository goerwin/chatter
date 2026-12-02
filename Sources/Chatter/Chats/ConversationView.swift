import AppKit
import SwiftUI

/// Content column width, so long lines stay easy to read on wide windows.
private let readableWidth: CGFloat = 760
/// How far messages fade out above the composer, instead of being cut off.
private let composerFade: CGFloat = 28

struct ConversationView: View {
    let model: ChatsModel
    let models: [ModelEntry]
    let onManageModels: () -> Void

    var body: some View {
        Group {
            if let chat = model.selectedChat, chat.messages.contains(where: { $0.status != .queued }) {
                MessageList(chat: chat, model: model, models: models, onOpenSettings: onManageModels)
                    .id(chat.id)
            } else if models.isEmpty {
                // Sending would only fail, so point to the one thing to do first.
                VStack(spacing: 12) {
                    Text("Add a model to start chatting")
                        .font(.title)
                        .fontWeight(.medium)
                        .foregroundStyle(.secondary)
                    Text("Use your Claude Code login, an API key, Apple Intelligence or a local server.")
                        .foregroundStyle(.secondary)
                    Button("Add a Model…", action: onManageModels)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .padding(.top, 4)
                }
                .multilineTextAlignment(.center)
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text("What can I help with?")
                    .font(.title)
                    .fontWeight(.medium)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Composer(model: model, models: models, onManageModels: onManageModels)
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
    let models: [ModelEntry]
    let onOpenSettings: () -> Void
    @State private var position = ScrollPosition(idType: ChatMessage.ID.self)
    @State private var followsReply = true
    /// The message the keyboard is on, while the list has keyboard focus.
    @State private var keyboardMessageID: ChatMessage.ID?
    /// The focused message's action the keyboard is on, if any (Tab inside the message).
    @State private var keyboardAction: Int?
    /// Changes each time Return or Space presses the focused action.
    @State private var activation: UUID?
    /// Each message's frame in the content, for Page Up and Page Down.
    @State private var frames: [ChatMessage.ID: CGRect] = [:]
    /// The content you can see, above the composer.
    @State private var visible = CGRect.zero
    @Environment(\.pasteboard) private var pasteboard

    private static let content = "messages"
    private var messages: [ChatMessage] { chat.messages.filter { $0.status != .queued } }

    var body: some View {
        let preparationMessage = model.modelSelection(of: chat).entry(in: models)?.preparationMessage ?? "Thinking…"
        ScrollView {
            // Lazy: only messages near the screen are laid out, so resizing the window or
            // the sidebar stays smooth in long chats.
            LazyVStack(alignment: .leading, spacing: 10) {
                if let instructions = chat.instructions {
                    InstructionsStrip(text: instructions)
                        .padding(.bottom, 6)
                        // Collapsed again when the chat starts over (`Chatter send --replace`).
                        .id(chat.messages.first?.id)
                }
                ForEach(messages) { message in
                    let isFocused = keyboardMessageID == message.id
                    MessageView(
                        message: message,
                        preparationMessage: preparationMessage,
                        isKeyboardFocused: isFocused,
                        focusedAction: isFocused ? keyboardAction.flatMap { MessageAction.all(for: message)[safe: $0] } : nil,
                        activation: isFocused ? activation : nil,
                        onRetry: message.id == chat.messages.last?.id && model.canRetry ? { model.retry() } : nil,
                        onOpenSettings: onOpenSettings,
                        fileURL: model.fileURL(of:),
                        onRemoveAttachment: { model.removeAttachment($0.id, from: message.id) }
                    )
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.content)) } action: { frames[message.id] = $0 }
                }
            }
            .frame(maxWidth: readableWidth)
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
            .coordinateSpace(.named(Self.content))
        }
        .background {
            MessageKeyboard(
                onFocusChange: { focused in
                    keyboardAction = nil
                    activation = nil
                    keyboardMessageID = focused ? messages.last?.id : nil
                    if let keyboardMessageID { position.scrollTo(id: keyboardMessageID) }
                },
                onKey: handle
            )
        }
        .scrollPosition($position)
        .scrollEdgeEffectStyle(.soft, for: .vertical)
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        // Stay at the bottom while content grows (a reply streaming in, or replies measuring
        // their height as the chat opens), unless you've scrolled up to read.
        .onScrollGeometryChange(for: ScrollGeometry.self, of: { $0 }) { old, new in
            visible = CGRect(x: 0, y: new.visibleRect.minY, width: new.visibleRect.width,
                             height: max(0, new.visibleRect.height - new.contentInsets.bottom))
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

    private func handle(_ key: MessageKeyboard.Key) -> Bool {
        guard let current = messages.firstIndex(where: { $0.id == keyboardMessageID }) else { return false }
        let actions = MessageAction.all(for: messages[current])
        switch key {
        case .up, .down:
            focus(min(messages.count - 1, max(0, current + (key == .up ? -1 : 1))))
        case .home:
            focus(0)
            position.scrollTo(edge: .top)
        case .end:
            focus(messages.count - 1)
            position.scrollTo(edge: .bottom)
        case .pageUp, .pageDown:
            let step = MessagePaging.step(
                down: key == .pageDown, focused: current,
                frames: messages.map { frames[$0.id] ?? .zero }, visible: visible
            )
            switch step {
            case .scroll(let y): withAnimation { position.scrollTo(y: y) }
            case .focus(let index, let atTop): focus(index, anchor: atTop ? .top : .bottom)
            case nil: break
            }
        case .copy(let asMarkdown):
            MessageCopy.copy(messages[current], asMarkdown: asMarkdown, to: pasteboard)
        case .activate:
            guard let keyboardAction, actions.indices.contains(keyboardAction) else { return false }
            // The button itself runs, so the keyboard gets the same checkmark as a click.
            activation = UUID()
        case .tab(let backward):
            // Forward: message, then each action, then out. Backward retraces those steps.
            let next = backward ? keyboardAction.map { $0 - 1 } : (keyboardAction ?? -1) + 1
            guard let next, next >= -1, next < actions.count else {
                keyboardAction = nil
                return false
            }
            keyboardAction = next >= 0 ? next : nil
            activation = nil
        }
        return true
    }

    private func focus(_ index: Int, anchor: UnitPoint? = nil) {
        keyboardAction = nil
        activation = nil
        keyboardMessageID = messages[index].id
        withAnimation { position.scrollTo(id: messages[index].id, anchor: anchor) }
    }
}

private struct Composer: View {
    @Bindable var model: ChatsModel
    let models: [ModelEntry]
    let onManageModels: () -> Void
    /// You're typing in the composer: its border shows the accent.
    @State private var isTyping = false
    @Environment(\.readingStyle) private var readingStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(model.queuedMessages) { message in
                QueuedMessageRow(text: message.content) { model.removeQueued(message.id) }
            }
            if !model.draftAttachments.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(model.draftAttachments) { attachment in
                            AttachmentChip(attachment: attachment, fileURL: model.fileURL(of: attachment)) {
                                model.removeDraftAttachment(attachment.id)
                            }
                        }
                    }
                }
                .scrollIndicators(.never)
            }
            if let error = model.attachmentError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            ComposerInput(text: $model.draft, focusRequest: model.selectedChatID, onFocusChange: { isTyping = $0 }, onSubmit: { model.send() })
                .overlay(alignment: .topLeading) {
                    if model.draft.isEmpty {
                        Text("Ask anything")
                            .font(.system(size: readingStyle.fontSize))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 6)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
            HStack(spacing: 4) {
                Button("Attach Files", systemImage: "plus", action: chooseFiles)
                    .labelStyle(.iconOnly)
                    .buttonStyle(IconButtonStyle(size: 24, cornerRadius: 7))
                    .font(.system(size: 13, weight: .medium))
                    .help("Attach files")
                ModelPicker(models: models, selection: $model.selection, onManage: onManageModels)
                if let entry = model.selection.entry(in: models), entry.source.supportsEffort {
                    EffortPicker(entry: entry, selection: $model.selection)
                }
                Spacer(minLength: 0)
                sendButton
            }
        }
        .padding(.top, 10)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .background(Palette.surface, in: .rect(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(isTyping ? AnyShapeStyle(.tint.opacity(0.55)) : AnyShapeStyle(Palette.border), lineWidth: isTyping ? 1.5 : 1)
        }
        .background {
            // A faint glow of the accent just outside the border while you type.
            RoundedRectangle(cornerRadius: 21).stroke(.tint.opacity(isTyping ? 0.3 : 0), lineWidth: 3).blur(radius: 3)
        }
        .animation(.easeOut(duration: 0.15), value: isTyping)
        .dropDestination(for: URL.self) { files, _ in
            model.attach(files.filter(\.isFileURL))
            return true
        }
        .frame(maxWidth: readableWidth)
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = "Attach"
        panel.message = "Choose text files, documents or PDFs to send with your message."
        guard let window = NSApp.keyWindow else { return }
        panel.beginSheetModal(for: window) { response in
            if response == .OK { model.attach(panel.urls) }
        }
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
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            Text(verbatim: text)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Remove queued message", systemImage: "xmark", action: onRemove)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .controlSize(.small)
                .foregroundStyle(.secondary)
        }
        .font(.callout)
        .padding(.vertical, 5)
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .background(Palette.conversation, in: .rect(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.border) }
    }
}

