import AppKit
import SwiftUI

/// Gives the message list one place in the keyboard focus (Tab). While it has focus, the
/// list handles the keys of a standard item list:
/// Up and Down move between messages; Page Up and Page Down move a screenful; Home and End
/// go to the first and last; Tab and Shift+Tab step through the focused message's actions;
/// Return or Space runs the focused action; C copies the message and Shift+C its Markdown.
struct MessageKeyboard: NSViewRepresentable {
    static let identifier = NSUserInterfaceItemIdentifier("messages")

    enum Key: Equatable {
        case up, down, pageUp, pageDown, home, end, activate, copy(asMarkdown: Bool), tab(backward: Bool)
    }

    let onFocusChange: (Bool) -> Void
    /// Returns false for keys it didn't use, so they do their usual thing.
    let onKey: (Key) -> Bool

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
        view.onKey = onKey
    }

    final class KeyView: NSView {
        var onFocusChange: (Bool) -> Void = { _ in }
        var onKey: (Key) -> Bool = { _ in false }

        override var acceptsFirstResponder: Bool { true }

        override func becomeFirstResponder() -> Bool {
            onFocusChange(true)
            return true
        }

        override func resignFirstResponder() -> Bool {
            onFocusChange(false)
            return true
        }

        /// Tab inside the focused message. False when it should leave the messages.
        func handleTab(backward: Bool) -> Bool { onKey(.tab(backward: backward)) }

        override func keyDown(with event: NSEvent) {
            let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
            let key: Key? = switch (event.keyCode, modifiers) {
            case (126, []): .up
            case (125, []): .down
            case (116, []): .pageUp
            case (121, []): .pageDown
            case (115, []), (126, .command): .home
            case (119, []), (125, .command): .end
            case (36, []), (76, []), (49, []): .activate
            case (8, []): .copy(asMarkdown: false)
            case (8, .shift): .copy(asMarkdown: true)
            default: nil
            }
            if let key, onKey(key) { return }
            super.keyDown(with: event)
        }
    }
}
