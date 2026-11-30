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
            key: "instructions", defaultValue: "none", values: "text",
            summary: "Instructions for every chat, sent to every model, like \"Keep answers short\". Edit them in Settings › General."
        ) { value, config throws(ConfigError) in
            config.instructions = try Config.string(value, "instructions")
        },
        Setting(
            key: "models", defaultValue: "none",
            values: #"`[{ "source": "claudeCode", "id": "opus", "name": "Opus", "effort": "high" }]`"#,
            summary: "The models in the picker, in order. Add them in Settings › Models. `source` is `claudeCode`, `anthropicAPI`, `appleIntelligence` or `localServer`; `name` and `effort` (`low` to `max`, Claude only) are optional."
        ) { value, config throws(ConfigError) in
            guard let list = value as? [Any] else {
                throw ConfigError(message: "\"models\" must be a list, like [{ \"source\": \"claudeCode\", \"id\": \"opus\" }].")
            }
            var keys: Set<String> = []
            config.models = try list.enumerated().map { index, item throws(ConfigError) in
                let label = "models[\(index)]"
                guard let item = item as? [String: Any] else { throw ConfigError(message: "\"\(label)\" must be an object.") }
                let sources = ModelSource.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ", ")
                guard let source = (item["source"] as? String).flatMap(ModelSource.init(rawValue:)) else {
                    throw ConfigError(message: "\"\(label).source\" must be one of \(sources).")
                }
                guard let id = item["id"] as? String, !id.trimmingCharacters(in: .whitespaces).isEmpty else {
                    throw ConfigError(message: "\"\(label).id\" must be the model's name at its source, like \"opus\".")
                }
                var effort: Effort?
                if let raw = item["effort"] {
                    guard let parsed = (raw as? String).flatMap(Effort.init(rawValue:)) else {
                        throw ConfigError(message: "\"\(label).effort\" must be one of \(Effort.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ", ")).")
                    }
                    guard source.supportsEffort else { throw ConfigError(message: "\"\(label).effort\" only applies to Claude models.") }
                    effort = parsed
                }
                let entry = ModelEntry(source: source, id: id, name: (item["name"] as? String) ?? id, effort: effort)
                guard keys.insert(entry.key).inserted else { throw ConfigError(message: "\"\(id)\" from \(source.rawValue) is listed twice in \"models\".") }
                return entry
            }
        },
        Setting(
            key: "defaultModel", defaultValue: "the one you used last", values: #"a model from `models`, as `"source:id"`, like `"claudeCode:haiku"`"#,
            summary: "The model for chats that other apps start (`Chatter send`) without `--model`. Set it in Settings › General."
        ) { value, config throws(ConfigError) in
            let key = try Config.string(value, "defaultModel")
            guard let source = key.split(separator: ":", maxSplits: 1).first.flatMap({ ModelSource(rawValue: String($0)) }),
                  key.count > source.rawValue.count + 1 else {
                throw ConfigError(message: "\"defaultModel\" must be a source and a model ID, like \"claudeCode:haiku\".")
            }
            config.defaultModel = key
        },
        Setting(
            key: "defaultEffort", defaultValue: "the model's own", values: "`\"low\"`, `\"medium\"`, `\"high\"`, `\"xhigh\"`, `\"max\"`",
            summary: "The effort for those chats, for Claude models. Set it in Settings › General."
        ) { value, config throws(ConfigError) in
            guard let effort = Effort(rawValue: try Config.string(value, "defaultEffort")) else {
                throw ConfigError(message: "\"defaultEffort\" must be one of \(Effort.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ", ")).")
            }
            config.defaultEffort = effort
        },
        Setting(
            key: "localServerURL", defaultValue: "`\"http://localhost:11434\"` (Ollama)", values: "a web address",
            summary: "Where your local server listens. LM Studio uses `http://localhost:1234`."
        ) { value, config throws(ConfigError) in
            guard let url = URL(string: try Config.string(value, "localServerURL")), url.scheme?.hasPrefix("http") == true, url.host != nil else {
                throw ConfigError(message: "\"localServerURL\" must be a web address, like \"http://localhost:11434\".")
            }
            config.localServerURL = url
        },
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
