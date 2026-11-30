import SwiftUI

/// Chatter's button: a word in a small rounded rectangle, with an optional key hint.
/// `prominent` fills it with the accent (darkened enough for white text); `stop` with the text color.
struct PillButtonStyle: ButtonStyle {
    enum Kind { case prominent, stop }

    var kind = Kind.prominent
    /// A key that also runs the button, like "↩".
    var keyHint: String?
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accentFill) private var accentFill

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.label
            if let keyHint {
                Text(keyHint).opacity(0.7).accessibilityHidden(true)
            }
        }
        .font(.system(size: 12.5, weight: .semibold))
        .foregroundStyle(foreground)
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background(background, in: .rect(cornerRadius: 9))
        .opacity(configuration.isPressed ? 0.8 : 1)
        .contentShape(.rect(cornerRadius: 9))
    }

    private var background: AnyShapeStyle {
        guard isEnabled else { return AnyShapeStyle(Palette.disabledFill) }
        return kind == .stop ? AnyShapeStyle(Palette.stopFill) : AnyShapeStyle(accentFill)
    }

    private var foreground: Color {
        guard isEnabled else { return Palette.disabledText }
        return kind == .stop ? Palette.stopText : Palette.onAccent
    }
}
