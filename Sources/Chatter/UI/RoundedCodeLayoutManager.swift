import AppKit

extension NSAttributedString.Key {
    /// Inline code. Drawn as a rounded chip around the text, instead of a background
    /// as tall as the whole line.
    static let inlineCode = NSAttributedString.Key("chatter.inlineCode")
}

final class RoundedCodeLayoutManager: NSLayoutManager {
    static let chipColor = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? .white.withAlphaComponent(0.1) : .black.withAlphaComponent(0.07)
    }

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
        guard let storage = textStorage, let container = textContainers.first else { return }
        let characters = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
        storage.enumerateAttribute(.inlineCode, in: characters) { value, range, _ in
            guard value != nil, let font = storage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont else { return }
            let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            enumerateEnclosingRects(forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container) { rect, _ in
                // Size the chip to the font, centered on the text, not to the line.
                let glyph = self.glyphIndex(for: NSPoint(x: rect.midX, y: rect.midY), in: container)
                let fragment = self.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
                let baseline = fragment.minY + self.location(forGlyphAt: glyph).y
                // The last character's kern (the space after the chip) is part of `rect`.
                let margin = ResponseMarkdown.codeChipMargin
                let chip = NSRect(
                    x: rect.minX - margin + 1 + origin.x, y: baseline - font.ascender - 2 + origin.y,
                    width: rect.width - 2 + 2, height: font.ascender - font.descender + 4
                )
                RoundedCodeLayoutManager.chipColor.setFill()
                NSBezierPath(roundedRect: chip, xRadius: 5, yRadius: 5).fill()
            }
        }
    }
}
