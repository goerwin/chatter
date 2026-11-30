import AppKit

extension NSAttributedString.Key {
    /// Inline code. Drawn as a rounded chip around the text, instead of a background
    /// as tall as the whole line.
    static let inlineCode = NSAttributedString.Key("chatter.inlineCode")
    /// A code block, by its Markdown identity. Drawn as one rounded box, with a copy button.
    static let codeBlock = NSAttributedString.Key("chatter.codeBlock")
    /// A code block's language tag, like "ts" (empty when it has none).
    static let codeLanguage = NSAttributedString.Key("chatter.codeLanguage")
    /// A block quote, by its Markdown identity. Drawn with a bar on its left.
    static let blockQuote = NSAttributedString.Key("chatter.blockQuote")
}

final class RoundedCodeLayoutManager: NSLayoutManager {
    static let chipColor = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? .white.withAlphaComponent(0.1) : .black.withAlphaComponent(0.07)
    }

    static let blockColor = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? .white.withAlphaComponent(0.06) : .black.withAlphaComponent(0.045)
    }

    /// The box of each code block, with the text it holds.
    func codeBlocks() -> [(range: NSRange, rect: NSRect)] {
        guard let storage = textStorage, let container = textContainers.first else { return [] }
        var blocks: [(NSRange, NSRect)] = []
        storage.enumerateAttribute(.codeBlock, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard value != nil, range.length > 0 else { return }
            let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            guard glyphs.length > 0 else { return }
            let first = lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
            let last = lineFragmentRect(forGlyphAt: NSMaxRange(glyphs) - 1, effectiveRange: nil)
            blocks.append((range, NSRect(x: 0, y: first.minY + 2, width: container.size.width, height: last.maxY - first.minY - 2)))
        }
        return blocks
    }

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
        guard let storage = textStorage, let container = textContainers.first else { return }
        for block in codeBlocks() {
            Self.blockColor.setFill()
            NSBezierPath(roundedRect: block.rect.offsetBy(dx: origin.x, dy: origin.y), xRadius: 8, yRadius: 8).fill()
        }
        storage.enumerateAttribute(.blockQuote, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            guard value != nil, glyphs.length > 0 else { return }
            let first = lineFragmentUsedRect(forGlyphAt: glyphs.location, effectiveRange: nil)
            let last = lineFragmentUsedRect(forGlyphAt: NSMaxRange(glyphs) - 1, effectiveRange: nil)
            NSColor.tertiaryLabelColor.setFill()
            let bar = NSRect(x: origin.x, y: first.minY + origin.y, width: 3, height: last.maxY - first.minY)
            NSBezierPath(roundedRect: bar, xRadius: 1.5, yRadius: 1.5).fill()
        }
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
