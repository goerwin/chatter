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
        view.onKeyDown = { event in Self.key(for: event).map(onKey) ?? false }
    }

    private static func key(for event: NSEvent) -> Key? {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        return switch (event.keyCode, modifiers) {
        case (KeyCode.upArrow, []): .up
        case (KeyCode.downArrow, []): .down
        case (KeyCode.pageUp, []): .pageUp
        case (KeyCode.pageDown, []): .pageDown
        case (KeyCode.home, []), (KeyCode.upArrow, .command): .home
        case (KeyCode.end, []), (KeyCode.downArrow, .command): .end
        case (KeyCode.return, []), (KeyCode.enter, []), (KeyCode.space, []): .activate
        case (KeyCode.c, []): .copy(asMarkdown: false)
        case (KeyCode.c, .shift): .copy(asMarkdown: true)
        default: nil
        }
    }

    final class KeyView: FocusableKeyView {
        var onKey: (Key) -> Bool = { _ in false }

        /// Tab inside the focused message. False when it should leave the messages.
        func handleTab(backward: Bool) -> Bool { onKey(.tab(backward: backward)) }
    }
}
