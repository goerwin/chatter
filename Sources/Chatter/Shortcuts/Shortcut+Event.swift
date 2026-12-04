import AppKit

extension Shortcut {
    /// The shortcut a key press makes, or nil for keys that can't be one: a shortcut needs
    /// Command, Control or Option, so plain typing never runs a command.
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        var modifiers: Set<Modifier> = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        guard !modifiers.isDisjoint(with: [.command, .control, .option]) else { return nil }
        let special: [UInt16: String] = [
            KeyCode.return: "\r", KeyCode.enter: "\r", KeyCode.tab: "\t", KeyCode.delete: "\u{8}", KeyCode.escape: "\u{1B}", KeyCode.space: " ",
            // Without modifiers, arrows read as control characters, not AppKit's arrow keys.
            KeyCode.upArrow: "\u{F700}", KeyCode.downArrow: "\u{F701}", KeyCode.leftArrow: "\u{F702}", KeyCode.rightArrow: "\u{F703}",
        ]
        // The key without Shift or Option applied ("l", not "¬" or "L").
        guard let key = special[event.keyCode] ?? event.characters(byApplyingModifiers: [])?.lowercased(),
              key.count == 1 else { return nil }
        self.init(key: key, modifiers: modifiers)
    }
}
