// User settings

import Cocoa
import ServiceManagement

enum Setting {
    static let connectAtLaunch = "connectAtLaunch"
    // place by tunnel name, and names of trusted networks
    static let wiFiRules = "wiFiRules"
    static let trustedWiFi = "trustedWiFi"
    // where the Mac was the last time
    static let wiFiPlace = "wiFiPlace"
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

// macOS keeps track of this
@available(macOS 13, *)
var isOpenAtLogin: Bool { return SMAppService.mainApp.status == .enabled }

// returns whether it is enabled after this
@available(macOS 13, *)
func setOpenAtLogin(_ enable: Bool) -> Bool {
    attempt("Failed to change the login item") {
        if enable {
            // this fails when the user disabled it in System Settings, which is handled below
            try? SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
    if enable, !isOpenAtLogin {
        showAlert("Peerlight can't be opened at login", "Allow Peerlight in System Settings > General > "
            + "Login Items & Extensions. Also make sure Peerlight is in the Applications folder.")
        SMAppService.openSystemSettingsLoginItems()
    }
    return isOpenAtLogin
}
