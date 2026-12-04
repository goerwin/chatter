import AppKit
import Carbon.HIToolbox

extension Shortcut {
    /// The shortcut a key press makes, or nil for keys that can't be one: a shortcut needs
    /// Command, Control or Option, or a function key, so plain typing never runs a command.
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        var modifiers: Set<Modifier> = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        let special: [UInt16: String] = [
            KeyCode.return: "\r", KeyCode.enter: "\r", KeyCode.tab: "\t", KeyCode.delete: "\u{8}", KeyCode.escape: "\u{1B}", KeyCode.space: " ",
            // Without modifiers, arrows read as control characters, not AppKit's arrow keys.
            KeyCode.upArrow: "\u{F700}", KeyCode.downArrow: "\u{F701}", KeyCode.leftArrow: "\u{F702}", KeyCode.rightArrow: "\u{F703}",
        ]
        // The key without Shift or Option applied ("l", not "¬" or "L").
        guard let key = special[event.keyCode] ?? Self.functionKeyCodes[event.keyCode] ?? event.characters(byApplyingModifiers: [])?.lowercased(),
              key.count == 1 else { return nil }
        self.init(key: key, modifiers: modifiers)
        guard isFunctionKey || !modifiers.isDisjoint(with: [.command, .control, .option]) else { return nil }
    }

    /// F1 to F20 by key code, like the arrows above.
    private static let functionKeyCodes: [UInt16: String] = Dictionary(uniqueKeysWithValues: zip(
        [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
         kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20].map(UInt16.init),
        (1...20).map { functionKeys["F\($0)"]! }
    ))
}
