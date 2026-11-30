import AppKit
import SwiftUI

struct MessageView: View {
    let message: ChatMessage
    let preparationMessage: String
    /// The keyboard is on this message (Option+Tab, then Up and Down).
    var isKeyboardFocused = false
    /// Set when the reply can be generated again.
    let onRetry: (() -> Void)?
    @State private var isHovered = false
    @Environment(\.pasteboard) private var pasteboard

    var body: some View {
        content
            .overlay {
                if isKeyboardFocused {
                    // Tall enough at the top to hold the copy buttons inside.
                    RoundedRectangle(cornerRadius: 12).strokeBorder(.tint, lineWidth: 2)
                        .padding(.horizontal, -8).padding(.bottom, -8).padding(.top, -32)
                }
            }
            .onHover { isHovered = $0 }
    }

    @ViewBuilder
    private var content: some View {
        switch message.role {
        case .user:
            VStack(alignment: .trailing, spacing: 6) {
                userBubble.overlay(alignment: .topTrailing) { copyButtons }
                // A message left without a reply, for example after quitting mid-reply.
                if let onRetry {
                    Button("Get reply", systemImage: "arrow.clockwise", action: onRetry)
                        .buttonStyle(.borderless)
                        .font(.callout)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        case .assistant:
            VStack(alignment: .leading, spacing: 10) {
                if !message.content.isEmpty {
                    MarkdownText(source: message.content)
                }
                status
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .topTrailing) { copyButtons }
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

    /// Icon pills at the message's corner, on hover or keyboard focus. Replies can also be
    /// copied as Markdown; your messages are copied as written.
    @ViewBuilder
    private var copyButtons: some View {
        if (isHovered || isKeyboardFocused), !message.content.isEmpty, message.status != .generating {
            HStack(spacing: 4) {
                CopyButton(title: "Copy", systemImage: "doc.on.doc", key: "C") {
                    MessageCopy.copy(message, asMarkdown: false, to: pasteboard)
                }
                if message.role == .assistant {
                    CopyButton(title: "Copy Markdown", systemImage: "number", key: "⇧C") {
                        MessageCopy.copy(message, asMarkdown: true, to: pasteboard)
                    }
                }
            }
            // In the gap above the message, so they never cover its text.
            .offset(y: -28)
            .transition(.opacity)
        }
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

/// An icon in a small pill that shows its title while hovered, then "Copied" after a click.
private struct CopyButton: View {
    let title: String
    let systemImage: String
    let key: String
    let action: () -> Void
    @State private var isHovered = false
    @State private var copied = false

    var body: some View {
        Button {
            action()
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(1.2))
                copied = false
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: copied ? "checkmark" : systemImage)
                    .frame(width: 12)
                if isHovered || copied {
                    Text(copied ? "Copied" : title).fixedSize()
                }
            }
            .font(.system(size: 11.5, weight: .semibold))
            .padding(.horizontal, 7)
            .frame(height: 22)
            .background(Palette.conversation, in: .rect(cornerRadius: 7))
            .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(Palette.border) }
            .contentShape(.rect(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering } }
        .help("\(title) (\(key))")
        .accessibilityLabel(title)
    }
}

enum MessageCopy {
    /// What Copy puts on the clipboard: a reply as readable text without Markdown symbols,
    /// or the Markdown itself; your messages exactly as written.
    static func text(for message: ChatMessage, asMarkdown: Bool) -> String {
        guard message.role == .assistant, !asMarkdown else { return message.content }
        return ResponseMarkdown.render(message.content, style: .body).string
    }

    @MainActor
    static func copy(_ message: ChatMessage, asMarkdown: Bool, to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        pasteboard.setString(text(for: message, asMarkdown: asMarkdown), forType: .string)
    }
}

extension EnvironmentValues {
    /// Where Copy writes. Tests use their own so they never touch the real clipboard.
    @Entry var pasteboard: NSPasteboard = .general
}
