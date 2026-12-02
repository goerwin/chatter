import AppKit
import SwiftUI

/// Selectable, wrapping text that renders Markdown.
struct MarkdownText: NSViewRepresentable {
    let source: String
    /// The code block whose copy button has keyboard focus.
    var focusedCodeBlock: Int?
    /// Changes when the keyboard presses the focused code block's copy button.
    var codeActivation: UUID?
    /// Keeps the text from getting shorter, for a reply that's still streaming in.
    var keepsHeight = false

    func makeNSView(context: Context) -> SelectableTextView {
        let view = SelectableTextView(style: context.environment.readingStyle)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateNSView(_ view: SelectableTextView, context: Context) {
        view.pasteboard = context.environment.pasteboard
        view.useAccent(context.environment.accent)
        view.focusedCodeBlock = focusedCodeBlock
        view.pressFocusedCodeButton(codeActivation)
        let heightChanged = view.keepsHeight != keepsHeight
        view.keepsHeight = keepsHeight
        let styleChanged = view.setStyle(context.environment.readingStyle)
        if view.update(source) || heightChanged || styleChanged { view.invalidateIntrinsicContentSize() }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: SelectableTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0 else { return nil }
        return CGSize(width: width, height: nsView.measuredSize(width: width).height)
    }
}

extension EnvironmentValues {
    /// The accent for AppKit text views (their cursor and selected text), which don't
    /// follow SwiftUI's tint. Nil: the system accent.
    @Entry var accent: NSColor? = nil
    /// Behind white text on accented buttons, dark enough for the text to stay readable.
    @Entry var accentFill = Color(nsColor: AccentColors.fill(.controlAccentColor))

    /// Where copy buttons write. Tests use their own so they never touch the real clipboard.
    @Entry var pasteboard: NSPasteboard = .general
}
