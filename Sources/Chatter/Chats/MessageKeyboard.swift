import AppKit
import SwiftUI

/// Gives the message list a place in the keyboard focus (Option+Tab). While it has focus,
/// Up and Down move between messages, C copies one and Shift+C copies it as Markdown.
struct MessageKeyboard: NSViewRepresentable {
    static let identifier = NSUserInterfaceItemIdentifier("messages")

    let onFocusChange: (Bool) -> Void
    let onMove: (Int) -> Void
    let onCopy: (_ asMarkdown: Bool) -> Void

    func makeNSView(context: Context) -> KeyView {
        let view = KeyView()
        view.identifier = Self.identifier
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.list)
        view.setAccessibilityLabel("Messages")
        return view
    }

    func updateNSView(_ view: KeyView, context: Context) {
        view.onFocusChange = onFocusChange
        view.onMove = onMove
        view.onCopy = onCopy
    }

    final class KeyView: NSView {
        var onFocusChange: (Bool) -> Void = { _ in }
        var onMove: (Int) -> Void = { _ in }
        var onCopy: (Bool) -> Void = { _ in }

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
            let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
            switch (event.keyCode, modifiers) {
            case (126, []): onMove(-1)  // Up Arrow
            case (125, []): onMove(1)   // Down Arrow
            case (8, []): onCopy(false) // C
            case (8, .shift): onCopy(true)
            default: super.keyDown(with: event)
            }
        }
    }
}
