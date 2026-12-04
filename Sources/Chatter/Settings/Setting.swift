import Foundation

/// One `config.json` setting: how it's read and written, and how the README describes it.
/// `Config.settings` is the only list of settings, so the parser, Settings' saving and the
/// README's table (`make docs`) always agree.
struct Setting: Sendable {
    let key: String
    /// The default, as Markdown.
    let defaultValue: String
    /// What it can be set to, as Markdown.
    let values: String
    /// What it does, as Markdown.
    let summary: String
    let read: @Sendable (Any, inout Config) throws(ConfigError) -> Void
    /// The JSON value for `config`, or nil for the default, which leaves the key out.
    let write: @Sendable (Config) -> Any?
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
        } write: { config in
            config.instructions
        },
        Setting(
            key: "accounts", defaultValue: "none",
            values: #"`[{ "id": "work", "name": "Work", "type": "anthropic", "keyHeader": "bearer" }]`"#,
            summary: "API accounts, like a company gateway. Add them in Settings › Models. `type` is `anthropic`, `openai` or `openaiCompatible`. `keyHeader` is `x-api-key` (default) or `bearer`, Anthropic only. Each Mac keeps its own key (Keychain), base URL, and whether the account is on, so this file can be the same on every Mac."
        ) { value, config throws(ConfigError) in
            guard let list = value as? [Any] else {
                throw ConfigError(message: "\"accounts\" must be a list, like [{ \"id\": \"work\", \"name\": \"Work\", \"type\": \"anthropic\" }].")
            }
            var ids: Set<String> = []
            config.accounts = try list.enumerated().map { index, item throws(ConfigError) in
                let label = "accounts[\(index)]"
                guard let item = item as? [String: Any] else { throw ConfigError(message: "\"\(label)\" must be an object.") }
                guard let id = item["id"] as? String, Account.isValidID(id) else {
                    throw ConfigError(message: "\"\(label).id\" must be lower case letters, digits and dashes, like \"work\".")
                }
                guard ids.insert(id).inserted else { throw ConfigError(message: "Two accounts have the ID \"\(id)\".") }
                guard let name = item["name"] as? String, !name.trimmingCharacters(in: .whitespaces).isEmpty else {
                    throw ConfigError(message: "\"\(label).name\" must be the name Settings shows, like \"Work\".")
                }
                guard let kind = (item["type"] as? String).flatMap(Account.Kind.init(rawValue:)) else {
                    throw ConfigError(message: "\"\(label).type\" must be one of \(Account.Kind.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ", ")).")
                }
                var account = Account(id: id, name: name, kind: kind)
                if let raw = item["keyHeader"] {
                    guard kind == .anthropic else { throw ConfigError(message: "\"\(label).keyHeader\" only applies to Anthropic accounts.") }
                    guard let header = (raw as? String).flatMap(Account.KeyHeader.init(rawValue:)) else {
                        throw ConfigError(message: "\"\(label).keyHeader\" must be \"x-api-key\" or \"bearer\".")
                    }
                    account.keyHeader = header
                }
                let unknown = Set(item.keys).subtracting(["id", "name", "type", "keyHeader"])
                if let key = unknown.sorted().first { throw ConfigError(message: "\"\(label)\" has an unknown field \"\(key)\".") }
                return account
            }
        } write: { config in
            config.accounts.isEmpty ? nil : config.accounts.map { account in
                var item: [String: Any] = ["id": account.id, "name": account.name, "type": account.kind.rawValue]
                if account.keyHeader != .apiKey { item["keyHeader"] = account.keyHeader.rawValue }
                return item
            }
        },
        Setting(
            key: "models", defaultValue: "none",
            values: #"`[{ "source": "claudeCode", "id": "opus", "name": "Opus", "effort": "high" }]`"#,
            summary: "The models in the picker, in order. Add them in Settings › Models. `source` is `claudeCode`, `codex`, `appleIntelligence` or an account's `id`; `name` and `effort` (`low` to `max`; Claude Code, Codex, Anthropic and OpenAI) are optional."
        ) { value, config throws(ConfigError) in
            guard let list = value as? [Any] else {
                throw ConfigError(message: "\"models\" must be a list, like [{ \"source\": \"claudeCode\", \"id\": \"opus\" }].")
            }
            let sources = ModelSource.builtIn + config.accounts.map(ModelSource.account)
            var keys: Set<String> = []
            config.models = try list.enumerated().map { index, item throws(ConfigError) in
                let label = "models[\(index)]"
                guard let item = item as? [String: Any] else { throw ConfigError(message: "\"\(label)\" must be an object.") }
                guard let source = sources.first(where: { $0.id == item["source"] as? String }) else {
                    throw ConfigError(message: "\"\(label).source\" must be one of \(sources.map { "\"\($0.id)\"" }.joined(separator: ", ")).")
                }
                guard let id = item["id"] as? String, !id.trimmingCharacters(in: .whitespaces).isEmpty else {
                    throw ConfigError(message: "\"\(label).id\" must be the model's name at its source, like \"opus\".")
                }
                var effort: Effort?
                if let raw = item["effort"] {
                    guard let parsed = (raw as? String).flatMap(Effort.init(rawValue:)) else {
                        throw ConfigError(message: "\"\(label).effort\" must be one of \(Effort.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ", ")).")
                    }
                    guard source.supportsEffort else { throw ConfigError(message: "\"\(label).effort\" doesn't apply to \(source.title) models.") }
                    effort = parsed
                }
                let entry = ModelEntry(source: source, id: id, name: (item["name"] as? String) ?? id, effort: effort)
                guard keys.insert(entry.key).inserted else { throw ConfigError(message: "\"\(id)\" from \(source.id) is listed twice in \"models\".") }
                return entry
            }
        } write: { config in
            config.models.isEmpty ? nil : config.models.map { entry in
                var item: [String: Any] = ["source": entry.source.id, "id": entry.id]
                if entry.name != entry.id { item["name"] = entry.name }
                if let effort = entry.effort { item["effort"] = effort.rawValue }
                return item
            }
        },
        Setting(
            key: "defaultModel", defaultValue: "the one you used last", values: #"a model from `models`, as `"source:id"`, like `"claudeCode:haiku"`"#,
            summary: "The model `Chatter send` uses without `--model`. Set it in Settings › General."
        ) { value, config throws(ConfigError) in
            let key = try Config.string(value, "defaultModel")
            let sources = ModelSource.builtIn.map(\.id) + config.accounts.map(\.id)
            guard let source = key.split(separator: ":", maxSplits: 1).first.map(String.init), sources.contains(source),
                  key.count > source.count + 1 else {
                throw ConfigError(message: "\"defaultModel\" must be a source and a model ID, like \"claudeCode:haiku\".")
            }
            config.defaultModel = key
        } write: { config in
            config.defaultModel
        },
        Setting(
            key: "defaultEffort", defaultValue: "the model's own", values: "`\"low\"`, `\"medium\"`, `\"high\"`, `\"xhigh\"`, `\"max\"`",
            summary: "The effort `Chatter send` uses without `--effort`, for models that take one. Set it in Settings › General."
        ) { value, config throws(ConfigError) in
            guard let effort = Effort(rawValue: try Config.string(value, "defaultEffort")) else {
                throw ConfigError(message: "\"defaultEffort\" must be one of \(Effort.allCases.map { "\"\($0.rawValue)\"" }.joined(separator: ", ")).")
            }
            config.defaultEffort = effort
        } write: { config in
            config.defaultEffort?.rawValue
        },
        Setting(
            key: "shortcuts", defaultValue: "none", values: #"`{ "Command": "keys" }` or `{ "Command": ["keys", "more keys"] }`"#,
            summary: #"Changes a command's shortcut, and `""` removes it. A list gives it several; the menu shows the first. A key set here is taken from any command that has it by default; two commands set here can't share one. Commands and keys are listed under [Shortcuts](#shortcuts)."#
        ) { value, config throws(ConfigError) in
            guard let shortcuts = value as? [String: Any] else {
                throw ConfigError(message: "\"shortcuts\" must be an object, like { \"Chat: Next Chat\": \"alt+l\" }.")
            }
            var owners: [Shortcut: String] = [:]
            for command in shortcuts.keys.sorted() {
                guard Command.allCases.contains(where: { $0.title == command }) else {
                    throw ConfigError(message: "There's no command named \"\(command)\". Use a name from the README, like \"Chat: Next Chat\".")
                }
                let key = "shortcuts.\(command)"
                let texts: [String]
                switch shortcuts[command]! {
                case let text as String: texts = text.isEmpty ? [] : [text]
                case let list as [Any]:
                    texts = try list.map { item throws(ConfigError) in
                        let text = try string(item, key)
                        guard !text.isEmpty else { throw ConfigError(message: "\"\(key)\" can't list an empty shortcut.") }
                        return text
                    }
                default: throw ConfigError(message: "\"\(key)\" must be keys in quotes, like \"alt+l\", or a list of them.")
                }
                var list: [Shortcut] = []
                for text in texts {
                    let shortcut = try Shortcut(text)
                    if let other = owners[shortcut], other != command {
                        throw ConfigError(message: "\"\(shortcut.text)\" is set for both \"\(other)\" and \"\(command)\". Give each command its own keys.")
                    }
                    owners[shortcut] = command
                    if !list.contains(shortcut) { list.append(shortcut) }
                }
                config.shortcuts[command] = list
            }
        } write: { config in
            config.shortcuts.isEmpty ? nil : config.shortcuts.mapValues { list -> Any in
                list.count == 1 ? list[0].text : list.isEmpty ? "" : list.map(\.text)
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

    static func choice<Choice: RawRepresentable & CaseIterable & Equatable & SendableMetatype>(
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
        } write: { config in
            let choice = config[keyPath: path]
            return choice == Config()[keyPath: path] ? nil : choice.rawValue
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
        } write: { config in
            guard let color = config[keyPath: path] else { return nil }
            return color.light == color.dark ? color.light.hex : ["light": color.light.hex, "dark": color.dark.hex]
        }
    }
}
