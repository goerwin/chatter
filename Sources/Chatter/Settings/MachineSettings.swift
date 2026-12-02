import Foundation
import Observation

/// Settings that belong to this Mac only and never go in the settings file, so the file can be
/// the same on every Mac: which sources are off here, each account's base URL, and the text size.
/// API keys are per Mac too, in the Keychain.
@MainActor
@Observable
final class MachineSettings {
    private static let offKey = "sourcesOff"
    private static let baseURLsKey = "accountBaseURLs"
    private static let textSizeKey = "textSize"
    /// The sizes View › Zoom In and Zoom Out step through, in points.
    static let textSizes: [CGFloat] = [11, 12, 13, 14, 15, 16, 18, 20, 22, 24]

    @ObservationIgnored private let defaults: UserDefaults
    /// The IDs of the sources turned off on this Mac. Anything else is on.
    private(set) var sourcesOff: Set<String>
    /// Account ID to base URL.
    private(set) var baseURLs: [String: URL]
    /// The messages' and message box's text size, in points.
    private(set) var textSize: CGFloat

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        sourcesOff = Set(defaults.stringArray(forKey: Self.offKey) ?? [])
        baseURLs = (defaults.dictionary(forKey: Self.baseURLsKey) as? [String: String] ?? [:]).compactMapValues(URL.init(string:))
        let saved = defaults.double(forKey: Self.textSizeKey)
        textSize = Self.textSizes.contains(saved) ? saved : ReadingTextStyle.defaultSize
    }

    var canZoomIn: Bool { textSize < Self.textSizes.last! }
    var canZoomOut: Bool { textSize > Self.textSizes.first! }

    /// Moves the text size one step up (`bigger`) or down.
    func zoom(bigger: Bool) {
        let next = bigger ? Self.textSizes.first { $0 > textSize } : Self.textSizes.last { $0 < textSize }
        if let next { setTextSize(next) }
    }

    func resetZoom() { setTextSize(ReadingTextStyle.defaultSize) }

    private func setTextSize(_ size: CGFloat) {
        textSize = size
        defaults.set(size, forKey: Self.textSizeKey)
    }

    func isOn(_ source: ModelSource) -> Bool { !sourcesOff.contains(source.id) }

    /// - Parameter id: a `ModelSource.id`.
    func setOn(_ on: Bool, source id: String) {
        if on { sourcesOff.remove(id) } else { sourcesOff.insert(id) }
        defaults.set(sourcesOff.sorted(), forKey: Self.offKey)
    }

    /// Nil: the account type's default.
    func setBaseURL(_ url: URL?, forAccount id: String) {
        baseURLs[id] = url
        defaults.set(baseURLs.mapValues(\.absoluteString), forKey: Self.baseURLsKey)
    }

    /// Forgets a deleted account.
    func forget(account id: String) {
        setBaseURL(nil, forAccount: id)
        if sourcesOff.contains(id) { setOn(true, source: id) }
    }

    /// The settings file's accounts, with this Mac's base URLs.
    func accounts(in config: Config) -> [Account] {
        config.accounts.map(local)
    }

    /// The models you can use on this Mac: `config.models` without the ones whose source is
    /// off here, with this Mac's base URLs.
    func models(in config: Config) -> [ModelEntry] {
        config.models.compactMap { entry in
            guard isOn(entry.source) else { return nil }
            var entry = entry
            if case .account(let account) = entry.source { entry.source = .account(local(account)) }
            return entry
        }
    }

    private func local(_ account: Account) -> Account {
        var account = account
        account.baseURL = baseURLs[account.id]
        return account
    }
}
