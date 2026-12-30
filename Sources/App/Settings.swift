// User settings

import Cocoa
import ServiceManagement

enum Setting {
    static let connectAtLaunch = "connectAtLaunch"
    static let openTunnels = "openTunnels"
    static let showPeers = "showPeers"
    static let systemColors = "systemColors"
    static let checkForUpdates = "checkForUpdates"
    static let notifyAboutOutages = "notifyAboutOutages"
    // results of the last check
    static let lastUpdateCheck = "lastUpdateCheck"
    static let latestVersion = "latestVersion"
    static let notifiedVersion = "notifiedVersion"

    static let defaults = [showPeers: true, checkForUpdates: true, notifyAboutOutages: true]
}

// Checkbox to open the app at login, macOS keeps track of the state
@available(macOS 13, *)
class LoginItemCheckbox: NSButton {
    convenience init() {
        self.init(checkboxWithTitle: "Open at login", target: nil, action: #selector(toggle))
        target = self
        updateState()
    }

    private func updateState() {
        state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc private func toggle() {
        let enable = state == .on
        attempt("Failed to change the login item") {
            if enable {
                // this fails when the user disabled it in System Settings, which is handled below
                try? SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        }
        updateState()
        if enable, state == .off {
            showAlert("Peerlight can't be opened at login", "Allow Peerlight in System Settings > General > "
                + "Login Items & Extensions. Also make sure Peerlight is in the Applications folder.")
            SMAppService.openSystemSettingsLoginItems()
        }
    }
}

func settingsWindow() -> NSWindow {
    func checkbox(_ title: String, _ setting: String) -> NSButton {
        let button = NSButton(checkboxWithTitle: title, target: nil, action: nil)
        button.bind(.value, to: NSUserDefaultsController.shared, withKeyPath: "values.\(setting)")
        return button
    }
    let stack = NSStackView(views: [
        checkbox("Show peers of open tunnels", Setting.showPeers),
        checkbox("Use standard macOS colors", Setting.systemColors),
        checkbox("Notify when a tunnel stops responding", Setting.notifyAboutOutages),
        checkbox("Check for updates once a day", Setting.checkForUpdates),
    ])
    if #available(macOS 13, *) { stack.insertArrangedSubview(LoginItemCheckbox(), at: 0) }
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
    // otherwise there is no space after the longest one
    stack.setHuggingPriority(.required, for: .horizontal)

    let window = NSWindow(contentRect: NSRect(origin: .zero, size: stack.fittingSize),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.title = "Peerlight settings"
    window.contentView = stack
    window.isReleasedWhenClosed = false
    window.center()
    return window
}
