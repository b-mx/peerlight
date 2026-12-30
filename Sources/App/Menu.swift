// Menu to manage tunnels, and the main menu

import Cocoa

private func menuItem(_ title: String, _ action: Selector? = nil, key: String = "") -> NSMenuItem {
    // items without an action are disabled
    return NSMenuItem(title: title, action: action, keyEquivalent: key)
}

func manageMenu(_ tunnels: [Tunnel], connectAtLaunch: [TunnelName]) -> NSMenu {
    let menu = NSMenu()
    for tunnel in tunnels {
        let launch = menuItem("Connect at launch", #selector(AppDelegate.toggleConnectAtLaunch(_:)))
        launch.state = connectAtLaunch.contains(tunnel.name) ? .on : .off

        let tunnelItem = menuItem(tunnel.name)
        tunnelItem.submenu = NSMenu()
        for item in [
            launch,
            menuItem("Edit tunnel…", #selector(AppDelegate.editConfiguration(_:))),
            .separator(),
            tunnel.isConnected ? menuItem("Remove tunnel (turn it off first)")
                : menuItem("Remove tunnel…", #selector(AppDelegate.removeConfiguration(_:))),
        ] {
            item.representedObject = tunnel.name
            tunnelItem.submenu!.addItem(item)
        }
        menu.addItem(tunnelItem)
    }
    return menu
}

// The main menu is never visible, but provides the standard shortcuts for windows and the editor
func mainMenu() -> NSMenu {
    let redo = menuItem("Redo", Selector(("redo:")), key: "z")
    redo.keyEquivalentModifierMask = [.command, .shift]
    let editItem = NSMenuItem()
    editItem.submenu = NSMenu(title: "Edit")
    for item in [
        menuItem("Undo", Selector(("undo:")), key: "z"), redo,
        menuItem("Cut", #selector(NSText.cut(_:)), key: "x"), menuItem("Copy", #selector(NSText.copy(_:)), key: "c"),
        menuItem("Paste", #selector(NSText.paste(_:)), key: "v"),
        menuItem("Select All", #selector(NSText.selectAll(_:)), key: "a"),
        menuItem("Close", #selector(NSWindow.performClose(_:)), key: "w"),
    ] {
        editItem.submenu!.addItem(item)
    }
    let menu = NSMenu()
    menu.addItem(NSMenuItem())
    menu.addItem(editItem)
    return menu
}
