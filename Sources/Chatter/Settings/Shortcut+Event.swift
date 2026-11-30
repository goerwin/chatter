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
        let special: [UInt16: String] = [36: "\r", 76: "\r", 48: "\t", 51: "\u{8}", 53: "\u{1B}", 49: " "]
        // The key without Shift or Option applied ("l", not "¬" or "L").
        guard let key = special[event.keyCode] ?? event.characters(byApplyingModifiers: [])?.lowercased(),
              key.count == 1 else { return nil }
        self.init(key: key, modifiers: modifiers)
    }
}
