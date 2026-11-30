import AppKit
import SwiftUI

/// Selectable, wrapping text that renders Markdown.
struct MarkdownText: NSViewRepresentable {
    let source: String
    var style = ReadingTextStyle.body

    func makeNSView(context: Context) -> SelectableTextView {
        let view = SelectableTextView(style: style)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateNSView(_ view: SelectableTextView, context: Context) {
        if view.update(source, rendersMarkdown: true) { view.invalidateIntrinsicContentSize() }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: SelectableTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0 else { return nil }
        return CGSize(width: width, height: nsView.measuredSize(width: width).height)
    }
}
