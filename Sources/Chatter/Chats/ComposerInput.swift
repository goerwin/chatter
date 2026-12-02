import AppKit
import SwiftUI

/// A text view that grows with its text between `minimumLines` and `maximumLines`.
/// Return submits and Shift+Return adds a new line.
struct ComposerInput: NSViewRepresentable {
    @Binding var text: String
    /// Focuses the input each time this value changes.
    let focusRequest: AnyHashable?
    var minimumLines = 2
    var maximumLines = 10
    /// Whether you're typing here (the text view has keyboard focus).
    var onFocusChange: (Bool) -> Void = { _ in }
    let onSubmit: () -> Void

    static let identifier = NSUserInterfaceItemIdentifier("composer")

    /// Puts the cursor in the composer of `window`.
    @MainActor
    static func focus(in window: NSWindow?) {
        guard let window, let view = window.contentView?.firstDescendant(where: { $0.identifier == identifier }) else { return }
        window.makeFirstResponder(view)
    }
    private static let inset = NSSize(width: 4, height: 6)

    func makeCoordinator() -> Coordinator { Coordinator(input: self) }

    func makeNSView(context: Context) -> NSScrollView {
        let view = InputTextView()
        view.delegate = context.coordinator
        view.isRichText = false
        view.allowsUndo = true
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.drawsBackground = false
        view.textColor = .labelColor
        view.textContainerInset = Self.inset
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.autoresizingMask = [.width]
        view.setAccessibilityLabel("Message")
        view.identifier = Self.identifier
        let scroll = InputScrollView()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        // Shown only once the text is taller than the composer (see `InputScrollView`).
        scroll.hasVerticalScroller = false
        scroll.documentView = view
        scroll.useThinScrollers()
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.input = self
        guard let view = scroll.documentView as? InputTextView else { return }
        view.onSubmit = onSubmit
        view.onFocusChange = onFocusChange
        let style = context.environment.readingStyle
        if view.font != style.font {
            view.font = style.font
            view.defaultParagraphStyle = style.paragraphStyle
            view.typingAttributes = [.font: style.font, .paragraphStyle: style.paragraphStyle, .foregroundColor: NSColor.labelColor]
            if let storage = view.textStorage {
                storage.addAttributes([.font: style.font, .paragraphStyle: style.paragraphStyle], range: NSRange(location: 0, length: storage.length))
            }
            scroll.needsLayout = true
        }
        // The cursor and selected text use the accent color.
        let accent = context.environment.accent ?? .controlAccentColor
        if view.insertionPointColor != accent {
            view.insertionPointColor = accent
            view.selectedTextAttributes = [.backgroundColor: accent.withAlphaComponent(0.3)]
        }
        if view.string != text {
            view.string = text
            scroll.needsLayout = true
        }
        if context.coordinator.focusRequest != focusRequest {
            context.coordinator.focusRequest = focusRequest
            view.wantsFocus = true
            view.focusIfNeeded()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        guard let width = proposal.width else { return nil }
        let measurer = context.coordinator.measurer
        let style = context.environment.readingStyle
        measurer.storage.setAttributedString(NSAttributedString(string: text, attributes: [
            .font: style.font, .paragraphStyle: style.paragraphStyle,
        ]))
        measurer.container.containerSize = NSSize(width: max(1, width - Self.inset.width * 2), height: .greatestFiniteMagnitude)
        measurer.layout.ensureLayout(for: measurer.container)
        let lineHeight = style.lineHeight(using: measurer.layout)
        let used = measurer.layout.usedRect(for: measurer.container).maxY
        let textHeight = max(used, measurer.layout.extraLineFragmentRect.maxY, lineHeight * CGFloat(minimumLines))
        let height = min(textHeight, lineHeight * CGFloat(maximumLines))
        return CGSize(width: width, height: ceil(height) + Self.inset.height * 2)
    }

    /// Measures text apart from the visible view, so sizing never changes it mid-layout.
    @MainActor
    final class Measurer {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        let container = NSTextContainer()

        init() {
            container.lineFragmentPadding = 0
            storage.addLayoutManager(layout)
            layout.addTextContainer(container)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var input: ComposerInput
        var focusRequest: AnyHashable?
        let measurer = Measurer()

        init(input: ComposerInput) {
            self.input = input
            focusRequest = input.focusRequest
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            input.text = view.string
            view.enclosingScrollView?.needsLayout = true
            view.scrollRangeToVisible(view.selectedRange())
        }
    }
}

/// Shows its scroll bar only while the text is taller than the composer. It decides from
/// its real size after layout: SwiftUI also measures at trial widths, where a few lines
/// wrap into many, and deciding there switched the bar on and off forever.
private final class InputScrollView: NSScrollView {
    override func layout() {
        super.layout()
        guard let view = documentView as? NSTextView, let container = view.textContainer, let layout = view.layoutManager else { return }
        layout.ensureLayout(for: container)
        let textHeight = ceil(max(layout.usedRect(for: container).maxY, layout.extraLineFragmentRect.maxY)) + view.textContainerInset.height * 2
        let height = max(contentSize.height, textHeight)
        if view.frame.height != height { view.setFrameSize(NSSize(width: contentSize.width, height: height)) }
        let overflows = textHeight > contentSize.height + 1
        if hasVerticalScroller != overflows { hasVerticalScroller = overflows }
    }
}

private final class InputTextView: NSTextView {
    var wantsFocus = true
    var onSubmit: (() -> Void)?
    var onFocusChange: (Bool) -> Void = { _ in }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { DispatchQueue.main.async { [weak self] in self?.onFocusChange(true) } }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted { DispatchQueue.main.async { [weak self] in self?.onFocusChange(false) } }
        return accepted
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        focusIfNeeded()
    }

    func focusIfNeeded() {
        guard wantsFocus, let window else { return }
        wantsFocus = false
        // While you move through the chat list, the focus stays there, like Mail's sidebar.
        // Clicking a chat brings you here to type (see `ChatSidebar`).
        if window.firstResponder is NSTableView { return }
        window.makeFirstResponder(self)
    }

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.shift, .command, .option, .control])
        // Marked text is an unfinished IME composition.
        if [KeyCode.return, KeyCode.enter].contains(event.keyCode), modifiers.isEmpty, !hasMarkedText() {
            onSubmit?()
        } else {
            super.keyDown(with: event)
        }
    }
}
