import AppKit

final class SelectableTextView: NSTextView {
    /// Where the code blocks' copy buttons write.
    var pasteboard: NSPasteboard = .general
    private var codeButtons: [CodeCopyButton] = []
    private var readingStyle: ReadingTextStyle
    private var sourceText: String?

    init(style: ReadingTextStyle) {
        readingStyle = style
        let storage = NSTextStorage()
        let layout = RoundedCodeLayoutManager()
        let container = NSTextContainer(containerSize: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        super.init(frame: .zero, textContainer: container)
        isEditable = false
        isRichText = true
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

    /// Shows the text in `style`, like after a zoom. Returns false when it's the one shown already.
    @discardableResult
    func setStyle(_ style: ReadingTextStyle) -> Bool {
        guard style != readingStyle else { return false }
        readingStyle = style
        font = style.font
        defaultParagraphStyle = style.paragraphStyle
        if let text = sourceText {
            sourceText = nil
            update(text)
        }
        return true
    }

    /// Renders `text` as Markdown. Returns false when it's what's shown already.
    @discardableResult
    func update(_ text: String) -> Bool {
        guard sourceText != text, let storage = textStorage else { return false }
        sourceText = text
        let rendered = ResponseMarkdown.render(text, style: readingStyle)
        let previousRange = NSRange(location: 0, length: storage.length)
        // A streaming reply usually only grows, so append instead of replacing everything.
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
        measurements.removeAll()
        needsLayout = true
        return true
    }

    override func layout() {
        super.layout()
        placeCodeButtons()
    }

    // A code block's copy button shows while the pointer is over that block.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self && area.userInfo?["codeBlocks"] != nil { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self, userInfo: ["codeBlocks": true]
        ))
    }

    /// Where the pointer is over this text, from its mouse events; nil when it's elsewhere.
    private var hoverPoint: NSPoint?

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        hoverPoint = point
        showCodeButton(at: point)
        // The text view would switch to the text cursor here, over the button too.
        if codeButtons.contains(where: { !$0.isHidden && $0.frame.contains(point) }) {
            NSCursor.pointingHand.set()
        } else {
            super.mouseMoved(with: event)
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if codeButtons.contains(where: { !$0.isHidden && $0.frame.contains(point) }) {
            NSCursor.pointingHand.set()
        } else {
            super.cursorUpdate(with: event)
        }
    }

    private var lastCodeActivation: UUID?

    /// Presses the focused code block's button once per new `activation`, like a click.
    func pressFocusedCodeButton(_ activation: UUID?) {
        guard let activation, activation != lastCodeActivation else { return }
        lastCodeActivation = activation
        if let focusedCodeBlock, codeButtons.indices.contains(focusedCodeBlock) { codeButtons[focusedCodeBlock].copyCode() }
    }

    /// The code block whose copy button has keyboard focus, shown with a focus ring.
    var focusedCodeBlock: Int? {
        didSet { if focusedCodeBlock != oldValue { showCodeButton(at: hoverPoint) } }
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        hoverPoint = convert(event.locationInWindow, from: nil)
        showCodeButton(at: hoverPoint)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        hoverPoint = nil
        showCodeButton(at: nil)
    }

    private func showCodeButton(at point: NSPoint?) {
        guard let layout = layoutManager as? RoundedCodeLayoutManager else { return }
        for (index, (button, block)) in zip(codeButtons, layout.codeBlocks()).enumerated() {
            button.isKeyboardFocused = index == focusedCodeBlock
            button.isHidden = !(button.isKeyboardFocused || (point.map { block.rect.contains($0) } ?? false))
        }
    }

    private var accent: NSColor?

    /// Selected text uses the accent color.
    func useAccent(_ color: NSColor?) {
        guard color != accent else { return }
        accent = color
        selectedTextAttributes = [.backgroundColor: (color ?? .controlAccentColor).withAlphaComponent(0.3)]
    }

    /// Links open with macOS: web pages in your browser, images, videos and files in
    /// their default apps.
    override func clicked(onLink link: Any, at charIndex: Int) {
        let url = (link as? URL) ?? (link as? String).flatMap(URL.init(string:))
        if let url { NSWorkspace.shared.open(url) }
    }

    /// Read-only text never scrolls its selection into view. Setting the text would
    /// otherwise scroll the whole chat away from the latest message.
    override func scrollRangeToVisible(_ range: NSRange) {}
    override func scrollToVisible(_ rect: NSRect) -> Bool { false }

    /// One copy button at the top right of each code block's box.
    private func placeCodeButtons() {
        guard let layout = layoutManager as? RoundedCodeLayoutManager, let container = textContainer, let storage = textStorage else { return }
        layout.ensureLayout(for: container)
        let blocks = layout.codeBlocks()
        while codeButtons.count < blocks.count {
            let button = CodeCopyButton()
            button.isHidden = true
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
        showCodeButton(at: hoverPoint)
    }

    /// Sizes already measured for the current text, by width. SwiftUI asks for the same
    /// width many times while it lays out, and re-measuring would redo all the text layout.
    private var measurements: [CGFloat: NSSize] = [:]

    /// While true, the measured height never shrinks for a width. Unfinished Markdown in a
    /// streaming reply can render shorter for a moment (a lone `1.` or an opening code fence),
    /// which would make the text jump.
    var keepsHeight = false {
        didSet {
            guard keepsHeight != oldValue else { return }
            tallest.removeAll()
            measurements.removeAll()
        }
    }

    /// The tallest height measured for each width while `keepsHeight` is on.
    private var tallest: [CGFloat: CGFloat] = [:]

    func measuredSize(width: CGFloat) -> NSSize {
        if let cached = measurements[width] { return cached }
        var size = measure(width: width)
        if keepsHeight {
            size.height = max(size.height, tallest[width] ?? 0)
            if tallest.count > 8 { tallest.removeAll() }
            tallest[width] = size.height
        }
        if measurements.count > 8 { measurements.removeAll() }
        measurements[width] = size
        return size
    }

    private func measure(width: CGFloat) -> NSSize {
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

/// Copies one code block: a fixed-size icon with hover and pressed backgrounds and a
/// pointing-hand cursor. After a click it shows a checkmark for a moment.
final class CodeCopyButton: NSButton {
    static let size: CGFloat = 24
    var code = ""
    var pasteboard: NSPasteboard = .general
    private var isHovered = false { didSet { needsDisplay = true; updateLabel() } }
    var isKeyboardFocused = false { didSet { needsDisplay = true; updateLabel() } }
    /// The button's name beside it, on hover and keyboard focus. The text view around
    /// the button keeps regular tooltips from showing.
    private let label = ButtonLabel()

    override var isHidden: Bool { didSet { updateLabel() } }
    override var frame: NSRect { didSet { updateLabel() } }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        label.removeFromSuperview()
        superview?.addSubview(label)
        updateLabel()
    }

    private func updateLabel() {
        label.text = toolTip ?? ""
        label.isHidden = isHidden || !(isHovered || isKeyboardFocused)
        let size = label.fittingSize
        label.frame = NSRect(x: frame.minX - size.width - 4, y: frame.midY - size.height / 2, width: size.width, height: size.height)
    }

    init() {
        super.init(frame: .zero)
        isBordered = false
        imagePosition = .imageOnly
        wantsLayer = true
        layer?.cornerRadius = 6
        showIcon("doc.on.doc")
        contentTintColor = .secondaryLabelColor
        toolTip = "Copy code"
        setAccessibilityLabel("Copy code")
        target = self
        action = #selector(copyCode)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isHighlighted: Bool { didSet { needsDisplay = true } }
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let alpha: CGFloat = isHighlighted ? 0.16 : isHovered ? 0.09 : 0
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(alpha).cgColor
            layer?.borderColor = NSColor.controlAccentColor.cgColor
        }
        layer?.borderWidth = isKeyboardFocused ? 2 : 0
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func cursorUpdate(with event: NSEvent) { NSCursor.pointingHand.set() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }

    @objc func copyCode() {
        pasteboard.clearContents()
        pasteboard.setString(code, forType: .string)
        showIcon("checkmark")
        contentTintColor = .controlAccentColor
        toolTip = "Copied"
        setAccessibilityLabel("Copied")
        updateLabel()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            self?.showIcon("doc.on.doc")
            self?.contentTintColor = .secondaryLabelColor
            self?.toolTip = "Copy code"
            self?.setAccessibilityLabel("Copy code")
            self?.updateLabel()
        }
    }

    private func showIcon(_ name: String) {
        image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
    }
}

/// A small rounded label, like a tooltip, that a view can show beside a button.
final class ButtonLabel: NSView {
    private let field = NSTextField(labelWithString: "")

    var text: String {
        get { field.stringValue }
        set { field.stringValue = newValue }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 5
        layer?.borderWidth = 1
        field.font = .systemFont(ofSize: 11, weight: .medium)
        field.textColor = .labelColor
        field.translatesAutoresizingMaskIntoConstraints = false
        addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            field.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            field.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
        ])
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
            layer?.borderColor = NSColor.separatorColor.cgColor
        }
    }
}
