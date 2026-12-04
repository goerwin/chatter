import AppKit

/// A menu item takes one shortcut, so a command's other shortcuts are answered here: they
/// press the command's menu item, which keeps its action and whether it's enabled.
enum ExtraShortcuts {
    @MainActor
    static func install(config: @escaping @MainActor () -> Config) -> Any {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard !(event.window?.firstResponder is ShortcutRecorder.RecorderView),
                  let shortcut = Shortcut(event: event),
                  let command = Command.allCases.first(where: { config().shortcuts(for: $0).dropFirst().contains(shortcut) }),
                  let menu = NSApp.mainMenu?.items.first(where: { $0.title == command.menu })?.submenu else { return event }
            menu.update()
            guard let index = menu.items.firstIndex(where: { $0.title == command.name }) else { return event }
            if menu.items[index].isEnabled { menu.performActionForItem(at: index) }
            return nil
        }!
    }
}
