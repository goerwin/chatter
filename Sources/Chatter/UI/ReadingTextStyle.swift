import AppKit
import SwiftUI

struct ReadingTextStyle: Equatable, Sendable {
    static let body = body(size: defaultSize)
    static let defaultSize: CGFloat = 14

    /// Messages and the message box at `size` points, with line spacing to match.
    static func body(size: CGFloat) -> ReadingTextStyle {
        ReadingTextStyle(fontSize: size, lineSpacing: (size * 2 / 7).rounded())
    }

    let fontSize: CGFloat
    let lineSpacing: CGFloat

    var font: NSFont { .systemFont(ofSize: fontSize) }

    var paragraphStyle: NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = lineSpacing
        return style
    }

    func lineHeight(using layout: NSLayoutManager) -> CGFloat {
        layout.defaultLineHeight(for: font) + lineSpacing
    }
}

extension EnvironmentValues {
    /// The messages' and message box's text style, at the text size chosen with View › Zoom.
    @Entry var readingStyle = ReadingTextStyle.body
}
