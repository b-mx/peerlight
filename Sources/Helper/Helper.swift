// Privileged helper: runs as root to connect and disconnect tunnels
//
// Any program of a user that is allowed below can connect to the helper. Never add functionality that changes
// configurations or that runs commands provided by the app, as that would allow every program to become root.

import Foundation
import SystemConfiguration

// administrators, and whoever is using the screen
func isAllowed(_ user: uid_t) -> Bool {
    var console: uid_t = 0
    if user == 0 || SCDynamicStoreCopyConsoleUser(nil, &console, nil) != nil && user == console { return true }
    guard let entry = getpwuid(user) else { return false }
    var groups = [Int32](repeating: 0, count: 256), count = Int32(groups.count)
    getgrouplist(entry.pointee.pw_name, Int32(bitPattern: entry.pointee.pw_gid), &groups, &count)
    // the group admin is always 80
    return groups.prefix(Int(max(0, min(count, 256)))).contains(80)
}

class Helper: NSObject, HelperProtocol, NSXPCListenerDelegate {
    private let wireGuard: WireGuard
    // only accessed from the main queue
    private var connections: [NSXPCConnection] = []
    private var watched: [String: DispatchSourceFileSystemObject] = [:]
    private var pendingNotification: DispatchWorkItem?

    init(wireGuard: WireGuard) {
        self.wireGuard = wireGuard
        super.init()
        watchDirectories()
    }

    // MARK: HelperProtocol

    func getVersion(reply: @escaping (String) -> Void) {
        reply(HelperConstants.version)
    }

    func getState(reply: @escaping ([String: [String]], [String], Bool) -> Void) {
        var tunnels: [String: [String]] = [:]
        for name in wireGuard.tunnelNames() {
            tunnels[name] = [wireGuard.interface(of: name) ?? "", wireGuard.configuration(of: name)]
        }
        reply(tunnels, [wireGuard.configurationDirectory], wireGuard.isInstalled)
    }

    func getPeerStatus(reply: @escaping ([TunnelInterface: [String: [Double]]]) -> Void) {
        reply(wireGuard.peerStatus())
    }

    func setTunnel(_ name: String, connected: Bool, reply: @escaping (String?) -> Void) {
        reply(wireGuard.setTunnel(name, connected: connected))
        DispatchQueue.main.async {
            // the run directory is created when connecting the first tunnel
            self.watchDirectories()
            self.notifyApps()
        }
    }

    func refreshEndpoints(of name: String, reply: @escaping () -> Void) {
        // looking up names can take long without a network, don't block other calls
        DispatchQueue.global().async {
            self.wireGuard.refreshEndpoints(of: name, now: Date())
            reply()
        }
    }

    // MARK: Connections

    func listener(_: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        guard isAllowed(connection.effectiveUserIdentifier) else { return false }
        connection.exportedInterface = NSXPCInterface(with: HelperProtocol.self)
        connection.exportedObject = self
        connection.remoteObjectInterface = NSXPCInterface(with: AppProtocol.self)
        connection.invalidationHandler = { [weak connection] in
            DispatchQueue.main.async {
                self.connections.removeAll { $0 === connection }
                self.exitWhenUnused()
            }
        }
        DispatchQueue.main.async { self.connections.append(connection) }
        connection.resume()
        return true
    }

    // launchd starts the helper again when needed, but considers it broken if it exits within 10 seconds
    private func exitWhenUnused() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
            if self.connections.isEmpty { exit(0) }
        }
    }

    // MARK: Changes

    private func watchDirectories() {
        for path in [wireGuard.configurationDirectory, wireGuard.runDirectory] where watched[path] == nil {
            let descriptor = open(path, O_EVTONLY)
            guard descriptor >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: descriptor, eventMask: [.write, .delete, .rename], queue: .main
            )
            source.setEventHandler { [weak self] in
                if !source.data.isDisjoint(with: [.delete, .rename]) {
                    source.cancel()
                    self?.watched[path] = nil
                }
                self?.notifyApps()
            }
            source.setCancelHandler { close(descriptor) }
            source.resume()
            watched[path] = source
        }
    }

    // changes come in bursts, so wait a moment to combine them
    private func notifyApps() {
        pendingNotification?.cancel()
        let notification = DispatchWorkItem {
            for connection in self.connections {
                (connection.remoteObjectProxy as? AppProtocol)?.stateChanged()
            }
        }
        pendingNotification = notification
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: notification)
    }
}
