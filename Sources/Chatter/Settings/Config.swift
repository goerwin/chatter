import Foundation

/// Settings from `~/.config/chatter/config.json`. The file holds only overrides;
/// missing keys keep these defaults.
struct Config: Equatable, Sendable {
    enum Layout: String, CaseIterable, Sendable {
        /// A flat sidebar next to the conversation.
        case studio
        /// The conversation sits on a raised card next to the sidebar.
        case inset
    }

    var layout = Layout.studio
    /// Nil: the system accent color.
    var accentColor: ThemeColor?
    /// Command title ("Chat: Next Chat") to its shortcuts, the first one shown in the menu;
    /// an empty list removes them.
    var shortcuts: [String: [Shortcut]] = [:]
    /// API accounts, like your company's gateway. Their keys are in the Keychain.
    var accounts: [Account] = []
    /// The models in the picker, in order. Empty until you add some in Settings.
    var models: [ModelEntry] = []
    /// The model `Chatter send` uses without `--model`, as a `ModelEntry.key` like
    /// "claudeCode:haiku". Nil: the one you used last.
    var defaultModel: String?
    /// The effort `Chatter send` uses without `--effort`. Nil: the model's own default.
    var defaultEffort: Effort?
    /// Your instructions for every chat, sent to every model after Chatter's own.
    var instructions: String?

    /// The model and effort for `Chatter send`, if you chose them. A default model that isn't
    /// among `models` (removed, or off on this Mac) is left out.
    func defaultSelection(in models: [ModelEntry]) -> ModelSelection? {
        let model = models.contains { $0.key == defaultModel } ? defaultModel : nil
        return model == nil && defaultEffort == nil ? nil : ModelSelection(key: model, effort: defaultEffort)
    }

    /// The shortcuts a command uses, the menu's first. A key the config gives to one command
    /// is taken from any command that has it by default.
    func shortcuts(for command: Command) -> [Shortcut] {
        if let shortcuts = shortcuts[command.title] { return shortcuts }
        return shortcuts.values.joined().contains(command.defaultShortcut) ? [] : [command.defaultShortcut]
    }
}

/// A color for light and dark mode.
struct ThemeColor: Equatable, Sendable {
    var light: RGBColor
    var dark: RGBColor
}

/// An sRGB color, 0...1 per channel.
struct RGBColor: Equatable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// Like "#7c83ff".
    var hex: String {
        "#" + [red, green, blue].map { String(format: "%02x", min(255, max(0, Int(($0 * 255).rounded())))) }.joined()
    }

    /// "#7C83FF" or "7c83ff".
    init?(hex: String) {
        let digits = hex.hasPrefix("#") ? hex.dropFirst() : Substring(hex)
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        red = Double(value >> 16 & 0xFF) / 255
        green = Double(value >> 8 & 0xFF) / 255
        blue = Double(value & 0xFF) / 255
    }
}

struct ConfigError: Error, Equatable, LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

extension Config {
    /// Parses the file. Empty or whitespace-only means all defaults.
    static func parse(_ data: Data) throws(ConfigError) -> Config {
        var config = Config()
        guard !String(decoding: data, as: UTF8.self).allSatisfy(\.isWhitespace) else { return config }
        let json: Any
        do {
            json = try JSONSerialization.jsonObject(with: data)
        } catch {
            let detail = (error as NSError).userInfo[NSDebugDescriptionErrorKey] as? String
            throw ConfigError(message: "It isn't valid JSON" + (detail.map { ": \($0)" } ?? "."))
        }
        guard let values = json as? [String: Any] else { throw ConfigError(message: "It must be a JSON object: { ... }.") }
        if let unknown = values.keys.sorted().first(where: { key in !settings.contains { $0.key == key } }) {
            throw ConfigError(message: "Unknown setting \"\(unknown)\". Settings are listed in the README.")
        }
        // In the list's order: models refer to accounts, so accounts come first.
        for setting in settings {
            if let value = values[setting.key] { try setting.read(value, &config) }
        }
        return config
    }
}
