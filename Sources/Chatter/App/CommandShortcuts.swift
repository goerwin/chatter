import AppKit

/// Runs commands' shortcuts before anything else sees the keys, by pressing the command's menu
/// item, which keeps its action and whether it's enabled. This lets a command have several
/// shortcuts (a menu item takes one), lets keys you set beat the app's own menus (Cmd+H
/// would hide the app), and keeps Option shortcuts from typing "¬" in the message box.
enum CommandShortcuts {
    @MainActor
    static func install(config: @escaping @MainActor () -> Config) -> Any {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard !(event.window?.firstResponder is ShortcutRecorder.RecorderView),
                  let shortcut = Shortcut(event: event),
                  let command = Command.allCases.first(where: { config().shortcuts(for: $0).contains(shortcut) }),
                  let menu = NSApp.mainMenu?.items.first(where: { $0.title == command.menu })?.submenu else { return event }
            menu.update()
            guard let index = menu.items.firstIndex(where: { $0.title == command.name }),
                  menu.items[index].isEnabled else { return event }
            menu.performActionForItem(at: index)
            return nil
        }!
    }
}
