import AppKit
import SwiftUI

/// Every color the app draws, in one place, each with a light and a dark value. Change a
/// color here and it changes everywhere. The accent comes from the system or the config
/// file (`accentColor`) through SwiftUI's tint.
enum Palette {
    /// Behind the messages and the composer, in both layouts.
    static let conversation = Color(nsColor: .textBackgroundColor)
    /// The composer card and quiet controls on the conversation.
    static let surface = dynamic(light: .black.withAlphaComponent(0.04), dark: .white.withAlphaComponent(0.06))
    /// Hairline borders: the composer, the inset layout's card, queued messages.
    static let border = dynamic(light: .black.withAlphaComponent(0.1), dark: .white.withAlphaComponent(0.12))
    /// Your messages: a soft wash of the accent behind normal text.
    static let userBubble = AnyShapeStyle(.tint.opacity(0.16))
    /// Text on the accent, like the send button.
    static let onAccent = Color.white
    /// A disabled button's fill and text.
    static let disabledFill = dynamic(light: .black.withAlphaComponent(0.06), dark: .white.withAlphaComponent(0.08))
    static let disabledText = Color(nsColor: .tertiaryLabelColor)
    /// The Stop button: the text color, so it stands apart from the accent.
    static let stopFill = Color(nsColor: .labelColor)
    static let stopText = Color(nsColor: .textBackgroundColor)

    static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }
}
