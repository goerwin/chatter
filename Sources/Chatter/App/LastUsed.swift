import Foundation

/// What you used last, remembered across launches: the model and effort new chats start
/// with, and the chat you had open.
@MainActor
final class LastUsed {
    private static let key = "lastModelSelection"
    private static let openChatKey = "openChat"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var selection: ModelSelection {
        get { defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(ModelSelection.self, from: $0) } ?? ModelSelection() }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.key) }
    }

    var openChat: Chat.ID? {
        get { defaults.string(forKey: Self.openChatKey).flatMap(UUID.init(uuidString:)) }
        set { defaults.set(newValue?.uuidString, forKey: Self.openChatKey) }
    }
}
