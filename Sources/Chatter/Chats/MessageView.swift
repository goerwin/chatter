import AppKit
import SwiftUI

struct MessageView: View {
    let message: ChatMessage
    let preparationMessage: String
    /// The keyboard is on this message (Tab to the messages, then Up and Down).
    var isKeyboardFocused = false
    /// The keyboard is on one of this message's actions (Tab inside the message).
    var focusedAction: MessageAction?
    /// Changes each time Return or Space presses the focused action.
    var activation: UUID?
    /// Set when the reply can be generated again.
    let onRetry: (() -> Void)?
    /// Opens Settings › Models, for errors that are fixed there.
    var onOpenSettings: (() -> Void)?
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
        .focusOutline(isKeyboardFocused && focusedAction == nil, cornerRadius: 12, inset: -8)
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
                    MarkdownText(source: message.content, focusedCodeBlock: focusedCodeBlock, codeActivation: focusedCodeBlock == nil ? nil : activation)
                }
                status
            }
        }
    }

    private var focusedCodeBlock: Int? {
        if case .copyCode(let index) = focusedAction { index } else { nil }
    }

    private var userBubble: some View {
        Text(ResponseMarkdown.linkedPlainText(message.content))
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
            if message.role == .user { focusedActionLabel }
            ActionButton(title: "Copy", systemImage: "doc.on.doc", isKeyboardFocused: focusedAction == .copy,
                         trigger: focusedAction == .copy ? activation : nil) {
                MessageCopy.copy(message, asMarkdown: false, to: pasteboard)
            }
            if message.role == .assistant {
                ActionButton(title: "Copy Markdown", systemImage: "number", isKeyboardFocused: focusedAction == .copyMarkdown,
                             trigger: focusedAction == .copyMarkdown ? activation : nil) {
                    MessageCopy.copy(message, asMarkdown: true, to: pasteboard)
                }
                focusedActionLabel
            }
        }
        .frame(height: ActionButton.size)
        .opacity(isVisible ? 1 : 0)
        .allowsHitTesting(isVisible)
        .accessibilityHidden(!isVisible)
        .animation(.easeOut(duration: 0.12), value: isVisible)
    }

    /// The focused button's name, shown beside the icons while the keyboard is on one,
    /// since tooltips only appear for the mouse.
    @ViewBuilder
    private var focusedActionLabel: some View {
        let label: String? = switch focusedAction {
        case .copy: "Copy"
        case .copyMarkdown: "Copy Markdown"
        default: nil
        }
        if let label {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
        }
    }

    /// Errors that say where to fix them name this page.
    static let settingsPage = "Settings › Models"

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
                if let onOpenSettings, message.error?.contains(Self.settingsPage) == true {
                    Button("Open Settings", action: onOpenSettings)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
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
    /// Changes when the keyboard presses this button (Return or Space).
    var trigger: UUID?
    let action: () -> Void
    @State private var done = false

    var body: some View {
        Button(action: run) {
            Image(systemName: done ? "checkmark" : systemImage)
                .font(.system(size: 12, weight: .medium))
        }
        .buttonStyle(IconButtonStyle(isDone: done))
        .focusOutline(isKeyboardFocused, cornerRadius: 8)
        .pointerStyle(.link)
        .help(done ? "Copied" : title)
        .accessibilityLabel(done ? "Copied" : title)
        .onChange(of: trigger) { if trigger != nil { run() } }
    }

    /// Clicking and the keyboard both land here, so both show the checkmark.
    private func run() {
        action()
        done = true
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            done = false
        }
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
    static func copy(_ message: ChatMessage, asMarkdown: Bool, to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        pasteboard.setString(text(for: message, asMarkdown: asMarkdown), forType: .string)
    }
}
