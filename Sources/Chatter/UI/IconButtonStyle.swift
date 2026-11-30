import SwiftUI

/// A square icon button with hover and pressed backgrounds.
struct IconButtonStyle: ButtonStyle {
    let size: CGFloat
    let cornerRadius: CGFloat
    /// Shows the icon in the accent, like right after a copy.
    var isDone = false
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isDone ? AnyShapeStyle(.tint) : AnyShapeStyle(isHovered ? .primary : .secondary))
            .frame(width: size, height: size)
            .background(Color.primary.opacity(configuration.isPressed ? 0.16 : isHovered ? 0.09 : 0), in: .rect(cornerRadius: cornerRadius))
            .contentShape(.rect(cornerRadius: cornerRadius))
            .onHover { isHovered = $0 }
    }
}
