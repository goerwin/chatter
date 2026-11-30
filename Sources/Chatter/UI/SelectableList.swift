import AppKit
import SwiftUI

extension View {
    /// A list row drawn as one rounded item: the whole row reacts to the pointer, and the
    /// selection uses the accent color, in the same shape as hover. Use it with
    /// `selectableListStyle()` on the list, which turns off the system's blue selection.
    func selectableRow(isSelected: Bool, isHovered: Bool, onHover: @escaping (Bool) -> Void) -> some View {
        padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? AnyShapeStyle(.tint.opacity(0.24)) : isHovered ? AnyShapeStyle(Palette.surface) : AnyShapeStyle(.clear),
                in: .rect(cornerRadius: 8)
            )
            .contentShape(.rect(cornerRadius: 8))
            .onHover(perform: onHover)
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
    }

    /// For lists whose rows use `selectableRow`: no system selection highlight, and a small
    /// gap between rows.
    func selectableListStyle(rowSpacing: CGFloat = 4) -> some View {
        background(ListTableStyle(rowSpacing: rowSpacing))
    }
}

/// SwiftUI's lists are tables underneath, and it has no settings for these two.
private struct ListTableStyle: NSViewRepresentable {
    let rowSpacing: CGFloat

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async { [weak view] in
            // The nearest list around this view.
            guard let view, let table = sequence(first: view, next: \.superview).lazy
                .compactMap({ $0.firstDescendant { $0 is NSTableView } as? NSTableView }).first else { return }
            if table.selectionHighlightStyle != .none { table.selectionHighlightStyle = .none }
            if table.intercellSpacing.height != rowSpacing {
                table.intercellSpacing = NSSize(width: table.intercellSpacing.width, height: rowSpacing)
            }
        }
    }
}
