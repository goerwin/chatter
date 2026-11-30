import Foundation
import Observation

/// Settings that belong to this Mac only and never go in the settings file, so the file can be
/// the same on every Mac: which sources are off here, and each account's base URL.
/// API keys are per Mac too, in the Keychain.
@MainActor
@Observable
final class MachineSettings {
    private static let offKey = "sourcesOff"
    private static let baseURLsKey = "accountBaseURLs"

    @ObservationIgnored private let defaults: UserDefaults
    /// The IDs of the sources turned off on this Mac. Anything else is on.
    private(set) var sourcesOff: Set<String>
    /// Account ID to base URL.
    private(set) var baseURLs: [String: URL]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        sourcesOff = Set(defaults.stringArray(forKey: Self.offKey) ?? [])
        baseURLs = (defaults.dictionary(forKey: Self.baseURLsKey) as? [String: String] ?? [:]).compactMapValues(URL.init(string:))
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
