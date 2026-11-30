import Foundation
import Observation

@MainActor
@Observable
final class ModelSettings {
    private static let selectedModelKey = "selectedModel"
    @ObservationIgnored private let defaults: UserDefaults

    var selectedModel: AIModel {
        didSet { defaults.set(selectedModel.rawValue, forKey: Self.selectedModelKey) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        selectedModel = defaults.string(forKey: Self.selectedModelKey).flatMap(AIModel.init(rawValue:)) ?? .gemma4E4B
    }
}
