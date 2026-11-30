import AppKit
import SwiftUI

extension Shortcut {
    var keyboardShortcut: KeyboardShortcut {
        var flags: EventModifiers = []
        if modifiers.contains(.command) { flags.insert(.command) }
        if modifiers.contains(.control) { flags.insert(.control) }
        if modifiers.contains(.option) { flags.insert(.option) }
        if modifiers.contains(.shift) { flags.insert(.shift) }
        return KeyboardShortcut(KeyEquivalent(Character(key)), modifiers: flags)
    }
}

extension ThemeColor {
    /// Follows the window's light or dark appearance.
    var color: Color { Color(nsColor: nsColor) }

    var nsColor: NSColor {
        NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
        }
    }
}

extension RGBColor {
    /// The color in sRGB, if it converts.
    init?(_ color: Color) {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        self.init(red: rgb.redComponent, green: rgb.greenComponent, blue: rgb.blueComponent)
    }
}

extension Config {
    func keyboardShortcut(for command: Command) -> KeyboardShortcut? {
        shortcut(for: command)?.keyboardShortcut
    }
}

extension View {
    /// The accent from the settings, softened with accessible contrast (`AccentColors`):
    /// the tint, the AppKit text views' accent, and the fill behind white text.
    func accentStyle(_ config: Config) -> some View {
        let base = config.accentColor?.nsColor ?? .controlAccentColor
        let soft = AccentColors.soft(base)
        return tint(Color(nsColor: soft))
            .environment(\.accent, soft)
            .environment(\.accentFill, Color(nsColor: AccentColors.fill(base)))
    }
}
