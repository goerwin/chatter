import AppKit
import SwiftUI

/// A borderless pull-down for the model, grouped by where each model runs. Unlike SwiftUI's
/// menus, it can take keyboard focus (Option+Tab), and Space, Return or Down Arrow open it.
struct ModelPicker: NSViewRepresentable {
    @Bindable var settings: ModelSettings

    func makeCoordinator() -> Coordinator { Coordinator(settings: settings) }

    func makeNSView(context: Context) -> ModelPopUpButton {
        let button = ModelPopUpButton(frame: .zero, pullsDown: true)
        button.isBordered = false
        button.font = .systemFont(ofSize: NSFont.systemFontSize)
        button.toolTip = "Model used for the next reply"
        button.setAccessibilityLabel("Model")
        let menu = button.menu!
        // A pull-down's first item is its title.
        menu.addItem(NSMenuItem())
        for source in AIModel.Source.allCases {
            menu.addItem(.sectionHeader(title: source.title))
            for model in AIModel.allCases where model.source == source {
                let item = NSMenuItem(title: model.title, action: #selector(Coordinator.choose(_:)), keyEquivalent: "")
                item.target = context.coordinator
                item.representedObject = model.rawValue
                menu.addItem(item)
            }
        }
        return button
    }

    func updateNSView(_ button: ModelPopUpButton, context: Context) {
        context.coordinator.settings = settings
        button.menu?.items.first?.title = settings.selectedModel.fullTitle
        for item in button.menu?.items.dropFirst() ?? [] {
            item.state = item.representedObject as? String == settings.selectedModel.rawValue ? .on : .off
        }
        button.invalidateIntrinsicContentSize()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ModelPopUpButton, context: Context) -> CGSize? {
        nsView.intrinsicContentSize
    }

    final class Coordinator: NSObject {
        var settings: ModelSettings

        init(settings: ModelSettings) { self.settings = settings }

        @MainActor @objc func choose(_ item: NSMenuItem) {
            if let model = (item.representedObject as? String).flatMap(AIModel.init(rawValue:)) {
                settings.selectedModel = model
            }
        }
    }
}

final class ModelPopUpButton: NSPopUpButton {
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
