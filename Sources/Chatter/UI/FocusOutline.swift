import SwiftUI

extension View {
    /// The accent outline around whatever has keyboard focus: subtle, like the composer's
    /// typing outline. `inset` below zero draws it outside the view.
    func focusOutline(_ isShown: Bool, cornerRadius: CGFloat, inset: CGFloat = 0, color: Color? = nil) -> some View {
        overlay {
            if isShown {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(color.map(AnyShapeStyle.init) ?? AnyShapeStyle(.tint), lineWidth: 1.5)
                    .opacity(0.55)
                    .padding(inset)
            }
        }
    }
}
