import AppKit
import SwiftUI

/// The composer's model pull-down: your models grouped by source, then Manage Models….
/// With no models it reads "Add a Model…" and opens Settings.
struct ModelPicker: NSViewRepresentable {
    static let identifier = NSUserInterfaceItemIdentifier("modelPicker")

    let models: [ModelEntry]
    let choice: ModelChoice
    let onManage: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> ComposerPopUpButton {
        let button = ComposerPopUpButton(identifier: Self.identifier, label: "Model")
        button.toolTip = "Model for the next reply"
        return button
    }

    func updateNSView(_ button: ComposerPopUpButton, context: Context) {
        let coordinator = context.coordinator
        coordinator.choice = choice
        coordinator.onManage = onManage
        let selected = choice.selected(in: models)
        let state = models.map(\.key) + [selected?.key ?? ""]
        if coordinator.builtFor != state {
            coordinator.builtFor = state
            let menu = button.menu!
            menu.removeAllItems()
            menu.addItem(NSMenuItem(title: selected?.name ?? "Add a Model…", action: nil, keyEquivalent: ""))
            for source in ModelSource.allCases {
                let entries = models.filter { $0.source == source }
                guard !entries.isEmpty else { continue }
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
        var choice: ModelChoice?
        var onManage: () -> Void = {}
        var builtFor: [String] = []

        @MainActor @objc func choose(_ item: NSMenuItem) { choice?.selectedKey = item.representedObject as? String }
        @MainActor @objc func manage() { onManage() }
    }
}

/// The composer's effort pull-down, for models that take an effort level.
struct EffortPicker: NSViewRepresentable {
    static let identifier = NSUserInterfaceItemIdentifier("effortPicker")

    let entry: ModelEntry
    let choice: ModelChoice

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> ComposerPopUpButton {
        let button = ComposerPopUpButton(identifier: Self.identifier, label: "Effort")
        button.toolTip = "How hard the model thinks before it answers"
        return button
    }

    func updateNSView(_ button: ComposerPopUpButton, context: Context) {
        let coordinator = context.coordinator
        coordinator.choice = choice
        coordinator.entry = entry
        let current = choice.effort(for: entry)
        let override = choice.effortOverrides[entry.key]
        let menu = button.menu!
        menu.removeAllItems()
        let title = NSMenuItem(title: current?.title ?? "Effort", action: nil, keyEquivalent: "")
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
        var choice: ModelChoice?
        var entry: ModelEntry?

        @MainActor @objc func choose(_ item: NSMenuItem) {
            guard let entry else { return }
            choice?.setEffort((item.representedObject as? String).flatMap(Effort.init(rawValue:)), for: entry)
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
        // 36 Return, 49 Space, 125 Down Arrow.
        if [36, 49, 125].contains(event.keyCode), event.modifierFlags.intersection([.command, .option, .control]).isEmpty {
            performClick(nil)
        } else {
            super.keyDown(with: event)
        }
    }
}
