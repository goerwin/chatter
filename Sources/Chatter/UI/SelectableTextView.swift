import AppKit

final class SelectableTextView: NSTextView {
    /// Where the code blocks' copy buttons write.
    var pasteboard: NSPasteboard = .general
    private var codeButtons: [CodeCopyButton] = []
    private let readingStyle: ReadingTextStyle
    private var sourceText: String?
    private var rendersMarkdown = false

    init(style: ReadingTextStyle) {
        readingStyle = style
        let storage = NSTextStorage()
        let layout = RoundedCodeLayoutManager()
        let container = NSTextContainer(containerSize: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        super.init(frame: .zero, textContainer: container)
        isEditable = false
        isRichText = false
        drawsBackground = false
        font = style.font
        defaultParagraphStyle = style.paragraphStyle
        textColor = .labelColor
        textContainerInset = .zero
        textContainer?.lineFragmentPadding = 0
        isHorizontallyResizable = false
        isVerticallyResizable = true
        textContainer?.widthTracksTextView = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @discardableResult
    func update(_ text: String, rendersMarkdown: Bool = false) -> Bool {
        guard sourceText != text || self.rendersMarkdown != rendersMarkdown,
              let storage = textStorage else { return false }
        sourceText = text
        let wasMarkdown = self.rendersMarkdown
        self.rendersMarkdown = rendersMarkdown
        isRichText = rendersMarkdown
        let attributes: [NSAttributedString.Key: Any] = [
            .font: readingStyle.font, .foregroundColor: textColor ?? NSColor.labelColor,
            .paragraphStyle: readingStyle.paragraphStyle,
        ]
        if rendersMarkdown {
            let rendered = ResponseMarkdown.render(text, style: readingStyle)
            let previousRange = NSRange(location: 0, length: storage.length)
            if rendered.length >= storage.length, rendered.attributedSubstring(from: previousRange).isEqual(to: storage) {
                storage.append(rendered.attributedSubstring(from: NSRange(location: storage.length, length: rendered.length - storage.length)))
            } else {
                let selection = selectedRanges
                storage.setAttributedString(rendered)
                selectedRanges = selection.map {
                    let range = $0.rangeValue
                    let location = min(range.location, rendered.length)
                    return NSValue(range: NSRange(location: location, length: min(range.length, rendered.length - location)))
                }
            }
        } else if !wasMarkdown, !string.isEmpty, text.hasPrefix(string) {
            storage.append(NSAttributedString(string: (text as NSString).substring(from: storage.length), attributes: attributes))
        } else {
            storage.setAttributedString(NSAttributedString(string: text, attributes: attributes))
        }
        needsLayout = true
        return true
    }

    override func layout() {
        super.layout()
        placeCodeButtons()
    }

    /// One copy button at the top right of each code block's box.
    private func placeCodeButtons() {
        guard let layout = layoutManager as? RoundedCodeLayoutManager, let container = textContainer, let storage = textStorage else { return }
        layout.ensureLayout(for: container)
        let blocks = layout.codeBlocks()
        while codeButtons.count < blocks.count {
            let button = CodeCopyButton()
            addSubview(button)
            codeButtons.append(button)
        }
        while codeButtons.count > blocks.count { codeButtons.removeLast().removeFromSuperview() }
        for (button, block) in zip(codeButtons, blocks) {
            let size = CodeCopyButton.size
            button.frame = NSRect(x: block.rect.maxX - size - 6, y: block.rect.minY + 6, width: size, height: size)
            button.code = (storage.string as NSString).substring(with: block.range).trimmingCharacters(in: .newlines)
            button.pasteboard = pasteboard
        }
    }

    func measuredSize(width: CGFloat) -> NSSize {
        guard let container = textContainer, let layout = layoutManager else { return NSSize(width: width, height: 18) }
        if frame.width != width { setFrameSize(NSSize(width: width, height: frame.height)) }
        container.containerSize = NSSize(width: max(1, width - textContainerInset.width * 2), height: .greatestFiniteMagnitude)
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container)
        return NSSize(
            width: ceil(used.width) + textContainerInset.width * 2,
            height: ceil(max(used.maxY, layout.extraLineFragmentRect.maxY)) + textContainerInset.height * 2
        )
    }
}

/// Copies one code block. A fixed-size icon; after a click it shows a checkmark for a moment.
final class CodeCopyButton: NSButton {
    static let size: CGFloat = 24
    var code = ""
    var pasteboard: NSPasteboard = .general

    init() {
        super.init(frame: .zero)
        isBordered = false
        bezelStyle = .accessoryBarAction
        imagePosition = .imageOnly
        showIcon("doc.on.doc")
        contentTintColor = .secondaryLabelColor
        toolTip = "Copy code"
        setAccessibilityLabel("Copy code")
        target = self
        action = #selector(copyCode)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }

    @objc private func copyCode() {
        pasteboard.clearContents()
        pasteboard.setString(code, forType: .string)
        showIcon("checkmark")
        contentTintColor = .controlAccentColor
        toolTip = "Copied"
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            self?.showIcon("doc.on.doc")
            self?.contentTintColor = .secondaryLabelColor
            self?.toolTip = "Copy code"
        }
    }

    private func showIcon(_ name: String) {
        image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
    }
}
