// Communication between the app and its privileged helper, over XPC

import Foundation

enum HelperConstants {
    // name of the launchd service, and of its files in /Library
    static let label = "io.github.b-mx.peerlight.helper"
    // copies of wg, wg-quick and what these need, only root can change them
    static let tools = "/Library/PrivilegedHelperTools/io.github.b-mx.peerlight.tools"
    // the first place where wg-quick itself looks for configurations
    static let configurations = "/etc/wireguard"
    // increase on every change to the helper, to have the app update an installed helper
    static let version = "4"
}

// name of the tunnel, this is the name of the configuration file without .conf
typealias TunnelName = String
// name of the network interface of a connected tunnel (eg: utun4)
typealias TunnelInterface = String

// XPC doesn't support Swift structs, so replies consist of simple types

@objc protocol HelperProtocol {
    func getVersion(reply: @escaping (String) -> Void)

    // tunnels: interface (empty if not connected) and public parts of the configuration by tunnel name
    // directories: where configurations are stored, new ones should be added to the last
    // installed: whether the copy of wg-quick is available
    func getState(reply: @escaping (_ tunnels: [String: [String]], _ directories: [String], _ installed: Bool) -> Void)

    // time of the last handshake (0 if none), amount of bytes sent and whether there is a preshared key (0 or 1),
    // by allowed IPs of the peer, by interface
    func getPeerStatus(reply: @escaping ([TunnelInterface: [String: [Double]]]) -> Void)

    // error is nil on success
    func setTunnel(_ name: String, connected: Bool, reply: @escaping (_ error: String?) -> Void)

    // look up the endpoints of peers without a recent handshake again, replies when done
    func refreshEndpoints(of name: String, reply: @escaping () -> Void)
}

@objc protocol AppProtocol {
    // tunnels or configurations have changed
    func stateChanged()
}

// same restrictions as wg-quick
func isValidTunnelName(_ name: String) -> Bool {
    return name.range(of: "\\A[a-zA-Z0-9_=+.-]{1,15}\\z", options: .regularExpression) != nil
}
