import AppKit

/// Calmer versions of the accent color, worked out for any color in light and dark mode,
/// that keep accessible contrast (WCAG 2.1).
enum AccentColors {
    /// For icons, outlines, focus rings and selection tints: a little less saturated and
    /// bright, and at least 3:1 against the window (the minimum for controls and icons).
    static func soft(_ base: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            let dark = isDark(appearance)
            var color = resolve(base, in: appearance)
            var (hue, saturation, brightness, alpha) = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0))
            color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
            color = NSColor(hue: hue, saturation: saturation * 0.8, brightness: min(brightness, dark ? 0.88 : 0.78), alpha: 1)
            return adjusted(color, toward: dark ? .white : .black, until: { contrast($0, background(dark)) >= 3 })
        }
    }

    /// Behind white text, like the Send button: the soft accent, darkened until white text
    /// on it reaches 4.5:1 (the minimum for text).
    static func fill(_ base: NSColor) -> NSColor {
        let soft = soft(base)
        return NSColor(name: nil) { appearance in
            adjusted(resolve(soft, in: appearance), toward: .black, until: { contrast(.white, $0) >= 4.5 })
        }
    }

    /// Blends toward `target` in small steps until `isGood`.
    private static func adjusted(_ color: NSColor, toward target: NSColor, until isGood: (NSColor) -> Bool) -> NSColor {
        var color = color
        for _ in 0..<40 where !isGood(color) {
            color = color.blended(withFraction: 0.05, of: target) ?? color
        }
        return color
    }

    private static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    /// The conversation's background in each mode.
    private static func background(_ dark: Bool) -> NSColor {
        dark ? NSColor(srgbRed: 0.118, green: 0.118, blue: 0.118, alpha: 1) : .white
    }

    private static func resolve(_ color: NSColor, in appearance: NSAppearance) -> NSColor {
        var resolved = color
        appearance.performAsCurrentDrawingAppearance { resolved = color.usingColorSpace(.sRGB) ?? color }
        return resolved
    }

    /// WCAG contrast ratio between two colors, 1 to 21.
    static func contrast(_ a: NSColor, _ b: NSColor) -> CGFloat {
        let (la, lb) = (luminance(a), luminance(b))
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    private static func luminance(_ color: NSColor) -> CGFloat {
        guard let rgb = color.usingColorSpace(.sRGB) else { return 0 }
        func channel(_ value: CGFloat) -> CGFloat { value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return 0.2126 * channel(rgb.redComponent) + 0.7152 * channel(rgb.greenComponent) + 0.0722 * channel(rgb.blueComponent)
    }
}
