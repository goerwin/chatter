import Foundation
import Observation

/// The model and effort chosen in the composer, remembered across launches.
@MainActor
@Observable
final class ModelChoice {
    private static let selectedKey = "selectedModel"
    private static let effortKey = "effortOverrides"
    @ObservationIgnored private let defaults: UserDefaults

    /// A `ModelEntry.key`. If that model was removed, the first model is used.
    var selectedKey: String? {
        didSet { defaults.set(selectedKey, forKey: Self.selectedKey) }
    }

    /// Effort chosen in the composer, per model key. Missing: the model's default.
    private(set) var effortOverrides: [String: Effort] {
        didSet { defaults.set(effortOverrides.mapValues(\.rawValue), forKey: Self.effortKey) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        selectedKey = defaults.string(forKey: Self.selectedKey)
        let saved = defaults.dictionary(forKey: Self.effortKey) as? [String: String] ?? [:]
        effortOverrides = saved.compactMapValues(Effort.init(rawValue:))
    }

    /// The selected model among `models`.
    func selected(in models: [ModelEntry]) -> ModelEntry? {
        models.first { $0.key == selectedKey } ?? models.first
    }

    /// The effort the next reply uses for `entry`.
    func effort(for entry: ModelEntry) -> Effort? {
        guard entry.source.supportsEffort else { return nil }
        return effortOverrides[entry.key] ?? entry.effort
    }

    /// `nil` goes back to the model's default.
    func setEffort(_ effort: Effort?, for entry: ModelEntry) {
        effortOverrides[entry.key] = effort
    }
}
