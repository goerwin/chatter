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
            .focusOutline(isSelected && isFocused, cornerRadius: 8)
            .contentShape(.rect(cornerRadius: 8))
            .onHover(perform: onHover)
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
    }

    /// For lists whose rows use `selectableRow`: no system selection highlight, and a small
    /// gap between rows.
    /// `onFocusChange` tells when the list gains or loses keyboard focus. `onDelete` runs for
    /// Backspace, Forward Delete (fn+Backspace) or Command+Backspace while it has focus.
    /// `onReturn` runs for Return while it has focus. `onClick` runs after a click selects a row.
    func selectableListStyle(
        rowSpacing: CGFloat = 4, onFocusChange: @escaping (Bool) -> Void = { _ in },
        onDelete: ((NSWindow?) -> Void)? = nil, onReturn: ((NSWindow?) -> Void)? = nil,
        onClick: ((NSWindow?) -> Void)? = nil
    ) -> some View {
        background(ListTableStyle(rowSpacing: rowSpacing, onFocusChange: onFocusChange, onDelete: onDelete, onReturn: onReturn, onClick: onClick))
    }
}

/// SwiftUI's lists are tables underneath, and it has no settings for these two.
private struct ListTableStyle: NSViewRepresentable {
    let rowSpacing: CGFloat
    let onFocusChange: (Bool) -> Void
    let onDelete: ((NSWindow?) -> Void)?
    let onReturn: ((NSWindow?) -> Void)?
    let onClick: ((NSWindow?) -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.onFocusChange = onFocusChange
        context.coordinator.onDelete = onDelete
        context.coordinator.onReturn = onReturn
        context.coordinator.onClick = onClick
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
        var onClick: ((NSWindow?) -> Void)?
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
            // The table takes delete keys before SwiftUI sees them. Clicks are watched here too,
            // because a SwiftUI tap gesture on a row stops the table from selecting it on macOS 26.
            if keyMonitor == nil {
                keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { [weak self] event in
                    let handled = MainActor.assumeIsolated { self?.handle(event) ?? false }
                    return handled ? nil : event
                }
            }
        }

        /// Backspace or Forward Delete, alone, with fn, or with Command; Return or Enter; a click.
        @MainActor private func handle(_ event: NSEvent) -> Bool {
            guard let table, event.window === table.window else { return false }
            if event.type == .leftMouseDown {
                let point = table.convert(event.locationInWindow, from: nil)
                if onClick != nil, !event.modifierFlags.contains(.control), table.row(at: point) >= 0 {
                    // The table tracks the click in its own loop; this runs once it has selected the row.
                    RunLoop.main.perform(inModes: [.default]) { [weak self] in
                        MainActor.assumeIsolated {
                            guard let self, let window = self.table?.window, window.attachedSheet == nil else { return }
                            self.onClick?(window)
                        }
                    }
                }
                return false
            }
            guard table.window?.firstResponder === table else { return false }
            let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
            if let onDelete, [KeyCode.delete, KeyCode.forwardDelete].contains(event.keyCode), modifiers.isSubset(of: .command) {
                onDelete(table.window)
                return true
            }
            if let onReturn, [KeyCode.return, KeyCode.enter].contains(event.keyCode), modifiers.isEmpty {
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
