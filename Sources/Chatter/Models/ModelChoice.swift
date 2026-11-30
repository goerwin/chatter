import Foundation

/// The model and effort you used last, remembered across launches. New chats start with it.
@MainActor
final class ModelChoice {
    private static let key = "lastModelSelection"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var last: ModelSelection {
        get { defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(ModelSelection.self, from: $0) } ?? ModelSelection() }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.key) }
    }
}
