import AppKit
import SwiftUI

/// The composer's model pull-down: your models grouped by source (Claude Code, an account's
/// name…), then Manage Models….
/// With no models it reads "Add a Model…" and opens Settings.
struct ModelPicker: NSViewRepresentable {
    static let identifier = NSUserInterfaceItemIdentifier("modelPicker")

    let models: [ModelEntry]
    @Binding var selection: ModelSelection
    let onManage: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> ComposerPopUpButton {
        let button = ComposerPopUpButton(identifier: Self.identifier, label: "Model")
        button.toolTip = "Model for the next reply"
        return button
    }

    func updateNSView(_ button: ComposerPopUpButton, context: Context) {
        let coordinator = context.coordinator
        coordinator.select = { key in selection.key = key }
        coordinator.onManage = onManage
        let selected = selection.entry(in: models)
        // Titles too: renaming an account renames its section.
        let state = models.map { "\($0.key)\t\($0.name)\t\($0.source.title)" } + [selected?.key ?? ""]
        if coordinator.builtFor != state {
            coordinator.builtFor = state
            let menu = button.menu!
            menu.removeAllItems()
            let title = NSMenuItem(title: selected?.fullName ?? "Add a Model…", action: nil, keyEquivalent: "")
            if let selected, selected.fullName != selected.name {
                // The source is dimmer, so the model name stands out.
                let font = button.font ?? .systemFont(ofSize: NSFont.systemFontSize)
                let label = NSMutableAttributedString(string: "\(selected.source.title) · ", attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor])
                label.append(NSAttributedString(string: selected.name, attributes: [.font: font, .foregroundColor: NSColor.labelColor]))
                title.attributedTitle = label
            }
            menu.addItem(title)
            var sources: [ModelSource] = []
            for entry in models where !sources.contains(entry.source) { sources.append(entry.source) }
            for source in sources {
                let entries = models.filter { $0.source == source }
                menu.addItem(.sectionHeader(title: source.title))
                for entry in entries {
                    let item = NSMenuItem(title: entry.name, action: #selector(Coordinator.choose(_:)), keyEquivalent: "")
                    item.target = coordinator
                    item.representedObject = entry.key
                    item.state = entry.key == selected?.key ? .on : .off
                    menu.addItem(item)
                }
            }
            if !models.isEmpty { menu.addItem(.separator()) }
            let manage = NSMenuItem(title: models.isEmpty ? "Add a Model…" : "Manage Models…", action: #selector(Coordinator.manage), keyEquivalent: "")
            manage.target = coordinator
            menu.addItem(manage)
            button.invalidateIntrinsicContentSize()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ComposerPopUpButton, context: Context) -> CGSize? {
        nsView.intrinsicContentSize
    }

    final class Coordinator: NSObject {
        var select: (String?) -> Void = { _ in }
        var onManage: () -> Void = {}
        var builtFor: [String] = []

        @MainActor @objc func choose(_ item: NSMenuItem) { select(item.representedObject as? String) }
        @MainActor @objc func manage() { onManage() }
    }
}

/// The composer's effort pull-down, for models that take an effort level.
struct EffortPicker: NSViewRepresentable {
    static let identifier = NSUserInterfaceItemIdentifier("effortPicker")

    let entry: ModelEntry
    @Binding var selection: ModelSelection

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> ComposerPopUpButton {
        let button = ComposerPopUpButton(identifier: Self.identifier, label: "Effort")
        button.toolTip = "How hard the model thinks before it answers"
        return button
    }

    func updateNSView(_ button: ComposerPopUpButton, context: Context) {
        let coordinator = context.coordinator
        coordinator.select = { effort in selection.effort = effort }
        let current = selection.effort(for: entry)
        let override = selection.effort
        let state = [current, override, entry.effort]
        guard coordinator.builtFor != state else { return }
        coordinator.builtFor = state
        let menu = button.menu!
        menu.removeAllItems()
        let title = NSMenuItem(title: current?.title ?? "Default", action: nil, keyEquivalent: "")
        title.image = NSImage(systemSymbolName: current?.symbol ?? "gauge.with.dots.needle.33percent", accessibilityDescription: nil)
        menu.addItem(title)
        let defaultItem = NSMenuItem(title: "Default" + (entry.effort.map { " (\($0.title))" } ?? ""), action: #selector(Coordinator.choose(_:)), keyEquivalent: "")
        defaultItem.target = coordinator
        defaultItem.state = override == nil ? .on : .off
        menu.addItem(defaultItem)
        menu.addItem(.separator())
        for effort in Effort.allCases {
            let item = NSMenuItem(title: effort.title, action: #selector(Coordinator.choose(_:)), keyEquivalent: "")
            item.target = coordinator
            item.representedObject = effort.rawValue
            item.image = NSImage(systemSymbolName: effort.symbol, accessibilityDescription: nil)
            item.state = override == effort ? .on : .off
            menu.addItem(item)
        }
        button.invalidateIntrinsicContentSize()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ComposerPopUpButton, context: Context) -> CGSize? {
        nsView.intrinsicContentSize
    }

    final class Coordinator: NSObject {
        var select: (Effort?) -> Void = { _ in }
        var builtFor: [Effort?] = []

        @MainActor @objc func choose(_ item: NSMenuItem) {
            select((item.representedObject as? String).flatMap(Effort.init(rawValue:)))
        }
    }
}

/// A borderless pull-down that can take keyboard focus (Tab), unlike SwiftUI's menus.
/// Space, Return or Down Arrow open it.
final class ComposerPopUpButton: NSPopUpButton {
    init(identifier: NSUserInterfaceItemIdentifier, label: String) {
        super.init(frame: .zero, pullsDown: true)
        self.identifier = identifier
        isBordered = false
        font = .systemFont(ofSize: NSFont.systemFontSize)
        setAccessibilityLabel(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }

    override func keyDown(with event: NSEvent) {
        if [KeyCode.return, KeyCode.space, KeyCode.downArrow].contains(event.keyCode), event.modifierFlags.intersection([.command, .option, .control]).isEmpty {
            performClick(nil)
        } else {
            super.keyDown(with: event)
        }
    }
}
