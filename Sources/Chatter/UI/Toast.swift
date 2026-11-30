import AppKit
import SwiftUI

/// Briefly tells you what just happened, like "Copied last reply". VoiceOver reads it too.
@MainActor
@Observable
final class Toaster {
    private(set) var message: String?
    @ObservationIgnored private var hiding: Task<Void, Never>?
    @ObservationIgnored private let duration: Duration

    init(duration: Duration = .seconds(1.5)) {
        self.duration = duration
    }

    func show(_ message: String) {
        self.message = message
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
        hiding?.cancel()
        hiding = Task { [weak self, duration] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.message = nil
        }
    }
}

/// Shows the toaster's message in a small capsule in the middle of the view.
struct ToastOverlay: ViewModifier {
    let toaster: Toaster
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.overlay {
            if let message = toaster.message {
                Label(message, systemImage: "checkmark")
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .glassEffect(.regular, in: .capsule)
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: toaster.message)
    }
}

extension View {
    func toasts(_ toaster: Toaster) -> some View { modifier(ToastOverlay(toaster: toaster)) }
}
