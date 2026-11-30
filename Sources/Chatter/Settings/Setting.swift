import Foundation

/// One `config.json` setting: how it's read and how the README describes it. `Config.settings`
/// is the only list of settings, so the parser, its errors and the README's table (`make docs`)
/// always agree.
struct Setting: Sendable {
    let key: String
    /// The default, as Markdown.
    let defaultValue: String
    /// What it can be set to, as Markdown.
    let values: String
    /// What it does, as Markdown.
    let summary: String
    let read: @Sendable (Any, inout Config) throws(ConfigError) -> Void
}

extension Config {
    /// Every setting, in the README's order.
    static let settings: [Setting] = [
        .choice("layout", \.layout, "How the conversation sits in the window: flat next to the sidebar, or on a raised card."),
        .color("accentColor", \.accentColor, default: "the system accent",
               "The color of your messages, the send button and other highlights."),
        Setting(
            key: "shortcuts", defaultValue: "none", values: #"`{ "Command": "keys" }`"#,
            summary: #"Changes a command's shortcut, and `""` removes it. A key set here is taken from any command that has it by default; two commands set here can't share one. Commands and keys are listed under [Shortcuts](#shortcuts)."#
        ) { value, config throws(ConfigError) in
            guard let shortcuts = value as? [String: Any] else {
                throw ConfigError(message: "\"shortcuts\" must be an object, like { \"Chat: Next Chat\": \"alt+l\" }.")
            }
            var owners: [Shortcut: String] = [:]
            for command in shortcuts.keys.sorted() {
                guard Command.allCases.contains(where: { $0.title == command }) else {
                    throw ConfigError(message: "There's no command named \"\(command)\". Use a name from the README, like \"Chat: Next Chat\".")
                }
                let text = try string(shortcuts[command]!, "shortcuts.\(command)")
                let shortcut = text.isEmpty ? nil : try Shortcut(text)
                if let shortcut {
                    if let other = owners[shortcut] {
                        throw ConfigError(message: "\"\(shortcut.text)\" is set for both \"\(other)\" and \"\(command)\". Give each command its own keys.")
                    }
                    owners[shortcut] = command
                }
                config.shortcuts[command] = .some(shortcut)
            }
        }
    ]

    /// The README's settings table.
    static var settingsMarkdown: String {
        let rows = settings.map { "| `\($0.key)` | \($0.defaultValue) | \($0.values) | \($0.summary) |" }
        return (["| Setting | Default | Values | What it does |", "| --- | --- | --- | --- |"] + rows).joined(separator: "\n") + "\n"
    }

    static func string(_ value: Any, _ key: String) throws(ConfigError) -> String {
        guard let string = value as? String else { throw ConfigError(message: "\"\(key)\" must be text in quotes.") }
        return string
    }
}

private extension Setting {
    typealias Path<Value> = WritableKeyPath<Config, Value> & Sendable

    static func choice<Choice: RawRepresentable & CaseIterable & SendableMetatype>(
        _ key: String, _ path: Path<Choice>, _ summary: String
    ) -> Setting where Choice.RawValue == String {
        let names = Choice.allCases.map { "\"\($0.rawValue)\"" }
        return Setting(
            key: key, defaultValue: "`\"\(Config()[keyPath: path].rawValue)\"`",
            values: names.map { "`\($0)`" }.joined(separator: ", "), summary: summary
        ) { value, config throws(ConfigError) in
            guard let choice = Choice(rawValue: try Config.string(value, key)) else {
                throw ConfigError(message: "\"\(key)\" must be one of \(names.joined(separator: ", ")).")
            }
            config[keyPath: path] = choice
        }
    }

    /// "#7c83ff" for both modes, or { "light": "#4f56d9", "dark": "#7c83ff" }.
    static func color(_ key: String, _ path: Path<ThemeColor?>, default: String, _ summary: String) -> Setting {
        let values = ##"`"#7c83ff"`, or `{ "light": "#4f56d9", "dark": "#7c83ff" }`"##
        return Setting(key: key, defaultValue: `default`, values: values, summary: summary) { value, config throws(ConfigError) in
            let message = "\"\(key)\" must be a color like \"#7c83ff\", or { \"light\": \"#4f56d9\", \"dark\": \"#7c83ff\" }."
            if let hex = value as? String {
                guard let color = RGBColor(hex: hex) else { throw ConfigError(message: message) }
                config[keyPath: path] = ThemeColor(light: color, dark: color)
                return
            }
            guard let modes = value as? [String: Any], Set(modes.keys) == ["light", "dark"],
                  let light = (modes["light"] as? String).flatMap(RGBColor.init(hex:)),
                  let dark = (modes["dark"] as? String).flatMap(RGBColor.init(hex:)) else { throw ConfigError(message: message) }
            config[keyPath: path] = ThemeColor(light: light, dark: dark)
        }
    }
}
