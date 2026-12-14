import AppKit

/// The menus in the menu bar while NotchFleet's window is open. They also give text fields
/// the usual editing shortcuts, like ⌘V in the onboarding window's address field.
@MainActor
enum AppMenu {
    struct Actions {
        let showWindow: @MainActor (WindowPane?) -> Void
        let checkForUpdates: (@MainActor () -> Void)?
        /// Quits, after asking if quitting would stop Peek and the cards by surprise.
        let quit: @MainActor () -> Void
    }

    static func make(_ actions: Actions) -> NSMenu {
        let main = NSMenu()
        main.addItem(submenu(appMenu(actions)))
        main.addItem(submenu(editMenu()))
        let window = windowMenu()
        main.addItem(submenu(window))
        let help = helpMenu()
        main.addItem(submenu(help))
        NSApp.windowsMenu = window
        NSApp.helpMenu = help
        return main
    }

    private static func appMenu(_ actions: Actions) -> NSMenu {
        let menu = NSMenu(title: "NotchFleet")
        menu.addItem(ActionMenuItem(title: "About NotchFleet") { actions.showWindow(.about) })
        if let checkForUpdates = actions.checkForUpdates {
            menu.addItem(ActionMenuItem(title: "Check for Updates…", action: checkForUpdates))
        }
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem(title: "Settings…", keyEquivalent: ",") { actions.showWindow(nil) })
        menu.addItem(.separator())
        menu.addItem(item("Hide NotchFleet", #selector(NSApplication.hide(_:)), "h"))
        let hideOthers = item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        menu.addItem(hideOthers)
        menu.addItem(item("Show All", #selector(NSApplication.unhideAllApplications(_:))))
        menu.addItem(.separator())
        menu.addItem(ActionMenuItem(title: "Quit NotchFleet", keyEquivalent: "q") { actions.quit() })
        return menu
    }

    private static func editMenu() -> NSMenu {
        let menu = NSMenu(title: "Edit")
        menu.addItem(item("Undo", Selector(("undo:")), "z"))
        let redo = item("Redo", Selector(("redo:")), "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(redo)
        menu.addItem(.separator())
        menu.addItem(item("Cut", #selector(NSText.cut(_:)), "x"))
        menu.addItem(item("Copy", #selector(NSText.copy(_:)), "c"))
        menu.addItem(item("Paste", #selector(NSText.paste(_:)), "v"))
        menu.addItem(item("Select All", #selector(NSText.selectAll(_:)), "a"))
        return menu
    }

    private static func windowMenu() -> NSMenu {
        let menu = NSMenu(title: "Window")
        menu.addItem(item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"))
        menu.addItem(item("Zoom", #selector(NSWindow.performZoom(_:))))
        menu.addItem(.separator())
        menu.addItem(item("Close", #selector(NSWindow.performClose(_:)), "w"))
        menu.addItem(.separator())
        menu.addItem(item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))))
        return menu
    }

    private static func helpMenu() -> NSMenu {
        let menu = NSMenu(title: "Help")
        menu.addItem(ActionMenuItem(title: "NotchFleet Website") { open("https://notchfleet.app") })
        menu.addItem(
            ActionMenuItem(title: "Star NotchFleet on GitHub") {
                open("https://github.com/kenil-kanani/notchfleet")
            })
        menu.addItem(
            ActionMenuItem(title: "Release Notes") {
                open("https://github.com/kenil-kanani/notchfleet/releases")
            })
        menu.addItem(
            ActionMenuItem(title: "Report a Problem…") {
                open("https://github.com/kenil-kanani/notchfleet/issues/new/choose")
            })
        return menu
    }

    private static func submenu(_ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    private static func item(_ title: String, _ action: Selector, _ key: String = "") -> NSMenuItem {
        NSMenuItem(title: title, action: action, keyEquivalent: key)
    }

    private static func open(_ address: String) {
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }
}
