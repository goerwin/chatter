import AppKit
import SwiftUI

struct MessageView: View {
    let message: ChatMessage
    let preparationMessage: String
    /// The keyboard is on this message (Tab to the messages, then Up and Down).
    var isKeyboardFocused = false
    /// The keyboard is on one of this message's actions (Tab inside the message).
    var focusedAction: MessageAction?
    /// Set when the reply can be generated again.
    let onRetry: (() -> Void)?
    @State private var isHovered = false
    @Environment(\.pasteboard) private var pasteboard

    var body: some View {
        VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 4) {
            content
            actions
        }
        .frame(maxWidth: .infinity, alignment: message.role == .user ? .trailing : .leading)
        // The whole message, its action row included, keeps the row shown while you reach it.
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .overlay {
            if isKeyboardFocused && focusedAction == nil {
                RoundedRectangle(cornerRadius: 12).strokeBorder(.tint, lineWidth: 2).padding(-8)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Copy") { MessageCopy.copy(message, asMarkdown: false, to: pasteboard) }
        .accessibilityAction(named: "Copy Markdown") { MessageCopy.copy(message, asMarkdown: true, to: pasteboard) }
    }

    @ViewBuilder
    private var content: some View {
        switch message.role {
        case .user:
            userBubble
            // A message left without a reply, for example after quitting mid-reply.
            if let onRetry {
                Button("Get reply", systemImage: "arrow.clockwise", action: onRetry)
                    .buttonStyle(.borderless)
                    .font(.callout)
            }
        case .assistant:
            VStack(alignment: .leading, spacing: 10) {
                if !message.content.isEmpty {
                    MarkdownText(source: message.content, focusedCodeBlock: {
                        if case .copyCode(let index) = focusedAction { index } else { nil }
                    }())
                }
                status
            }
        }
    }

    private var userBubble: some View {
        Text(verbatim: message.content)
            .font(.system(size: ReadingTextStyle.body.fontSize))
            .lineSpacing(ReadingTextStyle.body.lineSpacing)
            .textSelection(.enabled)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Palette.userBubble, in: .rect(cornerRadius: 18))
            .padding(.leading, 80)
    }

    /// Icons under the message, shown on hover or keyboard focus. Their space is always
    /// kept, so nothing moves when they appear. Replies can also be copied as Markdown.
    private var actions: some View {
        let isVisible = (isHovered || isKeyboardFocused) && !message.content.isEmpty && message.status != .generating
        return HStack(spacing: 2) {
            ActionButton(title: "Copy", systemImage: "doc.on.doc", isKeyboardFocused: focusedAction == .copy) {
                MessageCopy.copy(message, asMarkdown: false, to: pasteboard)
            }
            if message.role == .assistant {
                ActionButton(title: "Copy Markdown", systemImage: "number", isKeyboardFocused: focusedAction == .copyMarkdown) {
                    MessageCopy.copy(message, asMarkdown: true, to: pasteboard)
                }
            }
        }
        .frame(height: ActionButton.size)
        .opacity(isVisible ? 1 : 0)
        .allowsHitTesting(isVisible)
        .accessibilityHidden(!isVisible)
        .animation(.easeOut(duration: 0.12), value: isVisible)
    }

    @ViewBuilder
    private var status: some View {
        HStack(spacing: 12) {
            switch message.status {
            case .generating where message.content.isEmpty:
                ShimmerText(text: preparationMessage)
            case .generating, .queued, .complete:
                EmptyView()
            case .stopped:
                Text("Stopped").foregroundStyle(.secondary)
            case .failed:
                Label(message.error ?? "Something went wrong.", systemImage: "exclamationmark.triangle")
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
            if let onRetry {
                Button("Retry", systemImage: "arrow.clockwise", action: onRetry)
                    .labelStyle(.iconOnly)
                    .help("Retry reply")
            }
        }
        .font(.callout)
        .buttonStyle(.borderless)
    }
}

/// A fixed-size icon button with hover and pressed backgrounds and a pointing-hand cursor.
/// Its name is a tooltip, so it never changes size; after a click the icon becomes a
/// checkmark for a moment.
private struct ActionButton: View {
    static let size: CGFloat = 26

    let title: String
    let systemImage: String
    var isKeyboardFocused = false
    let action: () -> Void
    @State private var done = false

    var body: some View {
        Button {
            action()
            done = true
            Task {
                try? await Task.sleep(for: .seconds(1.2))
                done = false
            }
        } label: {
            Image(systemName: done ? "checkmark" : systemImage)
                .font(.system(size: 12, weight: .medium))
        }
        .buttonStyle(IconButtonStyle(isDone: done))
        .overlay {
            if isKeyboardFocused { RoundedRectangle(cornerRadius: 8).strokeBorder(.tint, lineWidth: 2) }
        }
        .pointerStyle(.link)
        .help(done ? "Copied" : title)
        .accessibilityLabel(title)
    }
}

private struct IconButtonStyle: ButtonStyle {
    let isDone: Bool
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isDone ? AnyShapeStyle(.tint) : AnyShapeStyle(isHovered ? .primary : .secondary))
            .frame(width: ActionButton.size, height: ActionButton.size)
            .background(
                Color.primary.opacity(configuration.isPressed ? 0.16 : isHovered ? 0.09 : 0),
                in: .rect(cornerRadius: 7)
            )
            .contentShape(.rect(cornerRadius: 7))
            .onHover { isHovered = $0 }
    }
}

enum MessageCopy {
    /// What Copy puts on the clipboard: a reply as readable text without Markdown symbols,
    /// or the Markdown itself; your messages exactly as written.
    static func text(for message: ChatMessage, asMarkdown: Bool) -> String {
        guard message.role == .assistant, !asMarkdown else { return message.content }
        return ResponseMarkdown.render(message.content, style: .body).string
    }

    /// The code inside each fenced block of a reply, without the fences.
    static func codeBlocks(in markdown: String) -> [String] {
        guard let parsed = try? AttributedString(markdown: markdown, options: .init(interpretedSyntax: .full)) else { return [] }
        var blocks: [(id: Int, text: String)] = []
        for (intent, range) in parsed.runs[\.presentationIntent] {
            guard let block = intent?.components.first(where: { if case .codeBlock = $0.kind { true } else { false } }) else { continue }
            let text = String(parsed[range].characters)
            if blocks.last?.id == block.identity { blocks[blocks.count - 1].text += text } else { blocks.append((block.identity, text)) }
        }
        return blocks.map { $0.text.trimmingCharacters(in: .newlines) }
    }

    @MainActor
    static func perform(_ action: MessageAction, on message: ChatMessage, to pasteboard: NSPasteboard) {
        switch action {
        case .copy: copy(message, asMarkdown: false, to: pasteboard)
        case .copyMarkdown: copy(message, asMarkdown: true, to: pasteboard)
        case .copyCode(let index):
            let blocks = codeBlocks(in: message.content)
            guard blocks.indices.contains(index) else { return }
            pasteboard.clearContents()
            pasteboard.setString(blocks[index], forType: .string)
        }
    }

    @MainActor
    static func copy(_ message: ChatMessage, asMarkdown: Bool, to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        pasteboard.setString(text(for: message, asMarkdown: asMarkdown), forType: .string)
    }
}
