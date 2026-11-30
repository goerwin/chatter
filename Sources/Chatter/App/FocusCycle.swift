import AppKit

/// Moves keyboard focus between the window's areas: the composer, the model and effort
/// pickers, the chat's instructions, the messages and the chat list. Tab and Shift+Tab move forward and back, like in any form.
@MainActor
enum FocusCycle {
    /// Handles Tab and Shift+Tab while one of the areas has focus. Other windows, like
    /// Settings, keep the usual Tab behavior.
    static func installTabKeys() -> Any {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
            guard event.keyCode == KeyCode.tab, modifiers.isSubset(of: .shift), let window = event.window,
                  let focused = window.firstResponder as? NSView,
                  targets(in: window).contains(where: { focused === $0 || focused.isDescendant(of: $0) }) else { return event }
            // Inside the messages, Tab first steps through the focused message's actions.
            if let messages = focused as? MessageKeyboard.KeyView, messages.handleTab(backward: modifiers.contains(.shift)) { return nil }
            move(by: modifiers.contains(.shift) ? -1 : 1, in: window)
            return nil
        }!
    }

    private static func move(by offset: Int, in window: NSWindow?) {
        guard let window else { return }
        let targets = targets(in: window)
        guard !targets.isEmpty else { return }
        let focused = window.firstResponder as? NSView
        let current = targets.firstIndex { target in focused.map { $0 === target || $0.isDescendant(of: target) } == true }
        let index = current.map { ($0 + offset + targets.count) % targets.count } ?? 0
        window.makeFirstResponder(targets[index])
    }

    /// The areas, in order.
    private static func targets(in window: NSWindow) -> [NSView] {
        guard let root = window.contentView else { return [] }
        return [
            root.firstDescendant { $0.identifier == ComposerInput.identifier },
            root.firstDescendant { $0.identifier == ModelPicker.identifier },
            root.firstDescendant { $0.identifier == EffortPicker.identifier },
            root.firstDescendant { $0.identifier == InstructionsStrip.identifier },
            root.firstDescendant { $0.identifier == MessageKeyboard.identifier },
            root.firstDescendant { $0 is NSTableView },
        ].compactMap { $0 }.filter { !$0.isHiddenOrHasHiddenAncestor && !$0.visibleRect.isEmpty }
    }
}

extension NSView {
    func firstDescendant(where matches: (NSView) -> Bool) -> NSView? {
        if matches(self) { return self }
        for subview in subviews {
            if let match = subview.firstDescendant(where: matches) { return match }
        }
        return nil
    }
}
