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

    /// Code in replies' code blocks, like One Dark and One Light (from Flyder). Each keeps
    /// at least 4.5:1 contrast on a code block in its mode.
    enum Code {
        static let keyword = shades(dark: 0xC678DD, light: 0xA626A4)
        static let string = shades(dark: 0x98C379, light: 0x3B7A1E)
        static let number = shades(dark: 0xD19A66, light: 0x985800)
        static let comment = shades(dark: 0x8A8A92, light: 0x6E6E73)
        /// Markdown headings in Markdown code blocks.
        static let heading = shades(dark: 0x61AFEF, light: 0x2B5FB4)
        /// Brackets, by nesting depth: three colors that repeat, like VS Code's.
        static let brackets = [shades(dark: 0xE5C07B, light: 0x8A6100), shades(dark: 0xDA70D6, light: 0xA0369B), shades(dark: 0x56B6C2, light: 0x0E7680)]

        private static func shades(dark: UInt32, light: UInt32) -> NSColor {
            func color(_ hex: UInt32) -> NSColor {
                NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
            }
            return NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? color(dark) : color(light) }
        }
    }
}
