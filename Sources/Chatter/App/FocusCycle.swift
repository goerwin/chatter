import AppKit

/// Moves keyboard focus between the window's areas: the composer, the model picker, the
/// messages and the chat list. Tab alone stays inside the composer's text.
@MainActor
enum FocusCycle {
    static func next(in window: NSWindow?) {
        guard let window, let root = window.contentView else { return }
        let targets: [NSView] = [
            root.firstDescendant { $0.identifier == ComposerInput.identifier },
            root.firstDescendant { $0 is ModelPopUpButton },
            root.firstDescendant { $0.identifier == MessageKeyboard.identifier },
            root.firstDescendant { $0 is NSTableView },
        ].compactMap { $0 }
        guard !targets.isEmpty else { return }
        let focused = window.firstResponder as? NSView
        let current = targets.firstIndex { target in focused.map { $0 === target || $0.isDescendant(of: target) } == true }
        window.makeFirstResponder(targets[current.map { ($0 + 1) % targets.count } ?? 0])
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
