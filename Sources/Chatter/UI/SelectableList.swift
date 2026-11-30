import AppKit
import SwiftUI

extension View {
    /// A list row drawn as one rounded item: the whole row reacts to the pointer, and the
    /// selection uses the accent color, in the same shape as hover. Use it with
    /// `selectableListStyle()` on the list, which turns off the system's blue selection.
    /// `isFocused`: the list has keyboard focus, so the selected row also gets an outline.
    func selectableRow(isSelected: Bool, isHovered: Bool, isFocused: Bool = false, onHover: @escaping (Bool) -> Void) -> some View {
        padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? AnyShapeStyle(.tint.opacity(0.24)) : isHovered ? AnyShapeStyle(Palette.surface) : AnyShapeStyle(.clear),
                in: .rect(cornerRadius: 8)
            )
            .overlay {
                if isSelected && isFocused { RoundedRectangle(cornerRadius: 8).strokeBorder(.tint, lineWidth: 2) }
            }
            .contentShape(.rect(cornerRadius: 8))
            .onHover(perform: onHover)
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
    }

    /// For lists whose rows use `selectableRow`: no system selection highlight, and a small
    /// gap between rows.
    /// `onFocusChange` tells when the list gains or loses keyboard focus. `onDelete` runs for
    /// Backspace, Forward Delete (fn+Backspace) or Command+Backspace while it has focus.
    /// `onReturn` runs for Return while it has focus.
    func selectableListStyle(
        rowSpacing: CGFloat = 4, onFocusChange: @escaping (Bool) -> Void = { _ in },
        onDelete: ((NSWindow?) -> Void)? = nil, onReturn: ((NSWindow?) -> Void)? = nil
    ) -> some View {
        background(ListTableStyle(rowSpacing: rowSpacing, onFocusChange: onFocusChange, onDelete: onDelete, onReturn: onReturn))
    }
}

/// SwiftUI's lists are tables underneath, and it has no settings for these two.
private struct ListTableStyle: NSViewRepresentable {
    let rowSpacing: CGFloat
    let onFocusChange: (Bool) -> Void
    let onDelete: ((NSWindow?) -> Void)?
    let onReturn: ((NSWindow?) -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.onFocusChange = onFocusChange
        context.coordinator.onDelete = onDelete
        context.coordinator.onReturn = onReturn
        DispatchQueue.main.async { [weak view] in
            // The nearest list around this view.
            guard let view, let table = sequence(first: view, next: \.superview).lazy
                .compactMap({ $0.firstDescendant { $0 is NSTableView } as? NSTableView }).first else { return }
            context.coordinator.watch(table)
            if table.selectionHighlightStyle != .none { table.selectionHighlightStyle = .none }
            if table.intercellSpacing.height != rowSpacing {
                table.intercellSpacing = NSSize(width: table.intercellSpacing.width, height: rowSpacing)
            }
        }
    }
}

extension ListTableStyle {
    /// Watches the window's focus, since SwiftUI doesn't report a list's keyboard focus.
    /// Only used on the main thread (KVO on the window's first responder fires there).
    final class Coordinator: NSObject, @unchecked Sendable {
        var onFocusChange: (Bool) -> Void = { _ in }
        var onDelete: ((NSWindow?) -> Void)?
        var onReturn: ((NSWindow?) -> Void)?
        private weak var table: NSTableView?
        private var observation: NSKeyValueObservation?
        private var keyMonitor: Any?
        private var isFocused = false

        deinit {
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        }

        @MainActor func watch(_ table: NSTableView) {
            guard table !== self.table, let window = table.window else { return }
            self.table = table
            observation = window.observe(\.firstResponder, options: [.initial, .new]) { [weak self] window, _ in
                MainActor.assumeIsolated { self?.update(window.firstResponder) }
            }
            // The table takes delete keys before SwiftUI sees them.
            if keyMonitor == nil {
                keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                    let handled = MainActor.assumeIsolated { self?.handleDelete(event) ?? false }
                    return handled ? nil : event
                }
            }
        }

        /// 51 is Backspace and 117 Forward Delete, alone, with fn, or with Command; 36 and 76
        /// are Return and Enter.
        @MainActor private func handleDelete(_ event: NSEvent) -> Bool {
            guard let table, event.window === table.window, table.window?.firstResponder === table else { return false }
            let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
            if let onDelete, [51, 117].contains(event.keyCode), modifiers.isSubset(of: .command) {
                onDelete(table.window)
                return true
            }
            if let onReturn, [36, 76].contains(event.keyCode), modifiers.isEmpty {
                onReturn(table.window)
                return true
            }
            return false
        }

        @MainActor private func update(_ responder: NSResponder?) {
            let focused = responder === table
            guard focused != isFocused else { return }
            isFocused = focused
            onFocusChange(focused)
        }
    }
}
