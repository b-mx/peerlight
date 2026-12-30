// Dialogs

import Cocoa

// returns the index of the button that was clicked, the first is the default
@discardableResult
func showAlert(_ title: String, _ message: String, buttons: [String] = ["OK"]) -> Int {
    NSApp.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = message
    buttons.forEach { alert.addButton(withTitle: $0) }
    return alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
}

// cancel is the default button, so this can be used for destructive actions
func confirm(_ title: String, _ message: String, button: String) -> Bool {
    return showAlert(title, message, buttons: ["Cancel", button]) == 1
}

// run body and inform the user of errors, returns whether it succeeded
@discardableResult
func attempt(_ failure: String, _ body: () throws -> Void) -> Bool {
    do {
        try body()
        return true
    } catch PrivilegedError.cancelled {
        return false
    } catch let PrivilegedError.failed(message) {
        showAlert(failure, message)
    } catch {
        showAlert(failure, error.localizedDescription)
    }
    return false
}
