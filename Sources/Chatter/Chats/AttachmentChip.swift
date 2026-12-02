import AppKit
import SwiftUI

/// A file's name with a document icon, and a remove button while it's still in the message box.
/// Clicking it shows the file in Finder.
struct AttachmentChip: View {
    let attachment: Attachment
    /// The file's kept copy. Nil: it's gone, so there's nothing to show.
    let fileURL: URL?
    var onRemove: (() -> Void)?

    var body: some View {
        HStack(spacing: 2) {
            Button {
                if let fileURL { NSWorkspace.shared.activateFileViewerSelecting([fileURL]) }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "doc.text")
                        .foregroundStyle(.secondary)
                    Text(verbatim: attachment.name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(fileURL == nil)
            .pointerStyle(fileURL == nil ? nil : .link)
            .help(fileURL == nil ? "\(attachment.name) is no longer there" : "Show \(attachment.name) in Finder")
            .accessibilityLabel(attachment.name)
            .accessibilityHint("Shows the file in Finder")
            if let onRemove {
                Button("Remove \(attachment.name)", systemImage: "xmark", action: onRemove)
                    .labelStyle(.iconOnly)
                    .buttonStyle(IconButtonStyle(size: 18, cornerRadius: 5))
                    .font(.system(size: 9, weight: .semibold))
                    .help("Remove")
            }
        }
        .font(.callout)
        // As wide as the name, up to a limit, instead of as wide as the space it's offered.
        .frame(maxWidth: 220, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
        .padding(.vertical, 5)
        .padding(.leading, 9)
        .padding(.trailing, onRemove == nil ? 10 : 4)
        .background(Palette.conversation, in: .rect(cornerRadius: 9))
        .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(Palette.border) }
    }
}
