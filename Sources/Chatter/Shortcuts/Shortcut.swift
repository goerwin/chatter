import Foundation

/// A keyboard shortcut written like "cmd+shift+n" or "alt+up".
struct Shortcut: Hashable, Sendable {
    enum Modifier: String, CaseIterable, Sendable {
        case command, control, option, shift
    }

    /// A lowercase character, or a special key's AppKit character.
    let key: String
    let modifiers: Set<Modifier>

    private static let modifierNames: [String: Modifier] = [
        "cmd": .command, "command": .command, "ctrl": .control, "control": .control,
        "alt": .option, "opt": .option, "option": .option, "shift": .shift,
    ]
    /// AppKit's function-key characters (NSUpArrowFunctionKey...) and plain control characters.
    private static let namedKeys: [String: String] = [
        "up": "\u{F700}", "down": "\u{F701}", "left": "\u{F702}", "right": "\u{F703}",
        "tab": "\t", "enter": "\r", "return": "\r", "escape": "\u{1B}", "esc": "\u{1B}",
        "delete": "\u{8}", "backspace": "\u{8}", "space": " ",
    ].merging(functionKeys.map { ($0.lowercased(), $1) }) { $1 }
    /// The names `text` uses for special keys (one per key).
    private static let keyNames: [String: String] = [
        "\u{F700}": "up", "\u{F701}": "down", "\u{F702}": "left", "\u{F703}": "right", "\t": "tab", "\r": "enter",
        "\u{1B}": "escape", "\u{8}": "delete", " ": "space",
    ].merging(functionKeys.map { ($1, $0.lowercased()) }) { $1 }
    /// "F1" to "F20" and AppKit's characters for them (NSF1FunctionKey...).
    static let functionKeys: [String: String] = Dictionary(uniqueKeysWithValues: (1...20).map {
        ("F\($0)", String(UnicodeScalar(0xF703 + $0)!))
    })

    /// F1 to F20 type nothing, so they can be shortcuts on their own.
    var isFunctionKey: Bool { Self.functionKeys.values.contains(key) }

    init(key: String, modifiers: Set<Modifier>) {
        self.key = key
        self.modifiers = modifiers
    }

    /// As written in the config file, like "cmd+shift+n" (`init(_:)` reads it back).
    var text: String {
        let order: [(Modifier, String)] = [(.command, "cmd"), (.control, "ctrl"), (.option, "alt"), (.shift, "shift")]
        return (order.filter { modifiers.contains($0.0) }.map(\.1) + [Self.keyNames[key] ?? key]).joined(separator: "+")
    }

    /// As menus show it, like "⌥⇧L".
    var symbols: String {
        let order: [(Modifier, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        let keySymbols: [String: String] = [
            "\u{F700}": "↑", "\u{F701}": "↓", "\u{F702}": "←", "\u{F703}": "→", "\t": "⇥", "\r": "↩",
            "\u{1B}": "⎋", "\u{8}": "⌫", " ": "Space",
        ].merging(Self.functionKeys.map { ($1, $0) }) { $1 }
        return order.filter { modifiers.contains($0.0) }.map(\.1).joined() + (keySymbols[key] ?? key.uppercased())
    }

    init(_ text: String) throws(ConfigError) {
        let parts = text.lowercased().split(separator: "+", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        // "cmd++" means Command and the plus key.
        let names = text.hasSuffix("++") ? Array(parts.dropLast(2)) + ["+"] : parts
        guard let keyName = names.last, !keyName.isEmpty else { throw Self.invalid(text) }
        var modifiers: Set<Modifier> = []
        for name in names.dropLast() {
            guard let modifier = Self.modifierNames[name] else { throw Self.invalid(text) }
            modifiers.insert(modifier)
        }
        if let named = Self.namedKeys[keyName] {
            key = named
        } else if keyName.count == 1 {
            key = keyName
        } else {
            throw Self.invalid(text)
        }
        self.modifiers = modifiers
    }

    private static func invalid(_ text: String) -> ConfigError {
        ConfigError(message: "\"\(text)\" isn't a shortcut. Write it like \"cmd+n\", \"alt+l\", \"cmd+enter\" or \"f3\".")
    }
}
