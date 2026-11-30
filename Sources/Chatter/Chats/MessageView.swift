import AppKit
import SwiftUI

struct MessageView: View {
    let message: ChatMessage
    let preparationMessage: String
    /// Set when the reply can be generated again.
    let onRetry: (() -> Void)?

    var body: some View {
        switch message.role {
        case .user:
            VStack(alignment: .trailing, spacing: 6) {
                userBubble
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
        }
    }

    private var userBubble: some View {
        Text(verbatim: message.content)
            .font(.system(size: ReadingTextStyle.body.fontSize))
            .lineSpacing(ReadingTextStyle.body.lineSpacing)
            .foregroundStyle(Palette.onAccent)
            .textSelection(.enabled)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.tint, in: .rect(cornerRadius: 18))
            .padding(.leading, 80)
    }

    @ViewBuilder
    private var status: some View {
        HStack(spacing: 12) {
            switch message.status {
            case .generating where message.content.isEmpty:
                ProgressView().controlSize(.small)
                Text(preparationMessage).foregroundStyle(.secondary)
            case .generating, .queued:
                EmptyView()
            case .complete:
                Button("Copy", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(message.content, forType: .string)
                }
                .help("Copy reply")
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
                    .help("Retry reply")
            }
        }
        .font(.callout)
        .buttonStyle(.borderless)
        .labelStyle(.iconOnly)
    }
}
