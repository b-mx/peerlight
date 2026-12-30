// Get tunnels to work again when their peers stop responding, and notify the user when that doesn't help
//
// wg-quick already updates routes and DNS when the network changes. What it doesn't do is look up the name of an
// endpoint again, so a server that got another address is never found until the tunnel is connected again.

import Foundation
import UserNotifications

// A period in which peers of a tunnel don't respond. Times should not include sleep.
struct Outage {
    // gives the first attempt a chance, so there is no notification about what solves itself
    static let reportAfter: TimeInterval = 30

    private let start: TimeInterval
    private var nextAttempt: TimeInterval
    private var attempts = 0
    private var isReported = false

    init(at time: TimeInterval) {
        start = time
        nextAttempt = time
    }

    // every minute at first, less often for something that is gone for longer
    mutating func shouldAttempt(at time: TimeInterval) -> Bool {
        guard time >= nextAttempt else { return false }
        attempts += 1
        nextAttempt = time + (attempts < 10 ? 60 : 15 * 60)
        return true
    }

    // once, or again after it was muted
    mutating func shouldReport(at time: TimeInterval) -> Bool {
        guard !isReported, time - start >= Outage.reportAfter else { return false }
        isReported = true
        return true
    }

    mutating func remindLater() { isReported = false }
}

enum NotificationAction {
    static let category = "outage"
    static let show = "show", mute = "mute"
    private static let prefix = "tunnel."

    static func identifier(for name: TunnelName) -> String { return prefix + name }

    static func tunnel(from identifier: String) -> TunnelName? {
        return identifier.hasPrefix(prefix) ? String(identifier.dropFirst(prefix.count)) : nil
    }

    static func register() {
        UNUserNotificationCenter.current().setNotificationCategories([UNNotificationCategory(
            identifier: category, actions: [
                UNNotificationAction(identifier: show, title: "Show Tunnel", options: .foreground),
                UNNotificationAction(identifier: mute, title: "Mute for 1 Hour"),
            ], intentIdentifiers: []
        )])
    }
}

func outageDescription(_ status: TunnelStatus) -> (title: String, body: String) {
    let failing = status.peers.filter { $0.health?.state == .failing }
    let what = failing.count == 1 ? failing[0].peer.endpoint ?? "A peer" : "\(failing.count) of \(status.peers.count) peers"
    return ("\(status.tunnel.name) is \(status.state == .failed ? "not responding" : "partly down")",
            "\(what) \(failing.count == 1 ? "doesn't" : "don't") respond. Peerlight keeps trying.")
}

// macOS asks the user to allow notifications the first time
func notify(_ identifier: String, title: String, body: String, category: String = "") {
    let center = UNUserNotificationCenter.current()
    center.requestAuthorization(options: [.alert]) { isAllowed, error in
        if let error = error { NSLog("Notifications: \(error)") }
        guard isAllowed else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.categoryIdentifier = category
        center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
    }
}
