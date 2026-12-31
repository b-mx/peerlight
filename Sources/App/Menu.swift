// The main menu

import Cocoa

private func menuItem(_ title: String, _ action: Selector? = nil, key: String = "") -> NSMenuItem {
    // items without an action are disabled
    return NSMenuItem(title: title, action: action, keyEquivalent: key)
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
