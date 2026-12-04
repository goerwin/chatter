import AppKit
import SwiftUI

extension ThemeColor {
    /// Follows the window's light or dark appearance.
    var color: Color { Color(nsColor: nsColor) }

    var nsColor: NSColor {
        .dynamic(light: light.nsColor, dark: dark.nsColor)
    }
}

extension RGBColor {
    var nsColor: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: 1) }
}

extension RGBColor {
    /// The color in sRGB, if it converts.
    init?(_ color: Color) {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        self.init(red: rgb.redComponent, green: rgb.greenComponent, blue: rgb.blueComponent)
    }
}

extension Config {
    /// The shortcut the menu shows; `CommandShortcuts` runs them all.
    func keyboardShortcut(for command: Command) -> KeyboardShortcut? {
        shortcuts(for: command).first?.keyboardShortcut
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
