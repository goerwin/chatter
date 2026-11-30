import AppKit

/// A view that takes keyboard focus (Tab), reports when it gains or loses it, and offers its
/// key presses to `onKeyDown`, which returns false for keys it didn't use.
class FocusableKeyView: NSView {
    var onFocusChange: (Bool) -> Void = { _ in }
    var onKeyDown: (NSEvent) -> Bool = { _ in false }

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        onFocusChange(true)
        return true
    }

    override func resignFirstResponder() -> Bool {
        onFocusChange(false)
        return true
    }

    override func keyDown(with event: NSEvent) {
        if !onKeyDown(event) { super.keyDown(with: event) }
    }
}
