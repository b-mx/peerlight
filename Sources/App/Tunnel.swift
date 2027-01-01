// Tunnels and the parts of their configuration that are shown in the menu

import Foundation
import Network

struct Tunnel {
    let name: TunnelName
    // nil if not connected
    var interface: TunnelInterface?
    var addresses: [String] = []
    var peers: [Peer] = []
    // false with "Table = off"
    var hasRoutes = true

    var isConnected: Bool { return interface != nil }

    init(name: TunnelName, interface: TunnelInterface? = nil, configuration: String = "") {
        self.name = name
        self.interface = interface

        var inPeer = false
        var key = ""
        for token in ConfigurationSyntax(configuration).tokens {
            let text = (configuration as NSString).substring(with: token.range)
            switch token.kind {
            case .section:
                inPeer = text.lowercased() == "[peer]"
                if inPeer { peers.append(Peer()) }
            case .key: key = text.lowercased()
            case .value:
                let values = text.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                switch key {
                case "address" where !inPeer: addresses += values
                case "table" where !inPeer: hasRoutes = values.first?.lowercased() != "off"
                case "endpoint" where inPeer: peers[peers.count - 1].endpoint = values.first
                case "presharedkey" where inPeer: peers[peers.count - 1].hasPresharedKey = !values.isEmpty
                case "allowedips" where inPeer: peers[peers.count - 1].allowedIPs += values
                default: break
                }
            case .command, .comment: break
            }
        }
    }
}

// Empty without peers. Doesn't say that a tunnel is safe, as only the user knows how the key got to the other side.
func presharedKeySummary(_ peers: [Peer]) -> [String] {
    let missing = peers.filter { !$0.hasPresharedKey }
    if peers.isEmpty { return [] }
    if missing.isEmpty { return [peers.count == 1 ? "Set" : "Set for all peers"] }
    if missing.count == peers.count { return ["None"] }
    return missing.map { "Missing for \($0.endpoint ?? $0.allowedIPs.first ?? "a peer without endpoint")" }
}

struct Peer: Equatable {
    var endpoint: String?
    var allowedIPs: [String] = []
    var hasPresharedKey = false

    // same as the helper uses to identify peers: allowed IPs the way they are written by wg
    var id: String {
        return allowedIPs.isEmpty ? "(none)" : Set(allowedIPs.map(networkAddress)).sorted().joined(separator: ",")
    }
}

// The network of an address the way it is written by wg, eg: 10.0.0.0/24 for 10.0.0.1/24
func networkAddress(_ text: String) -> String {
    let parts = text.components(separatedBy: "/")
    guard parts.count <= 2, let bits = addressLength(parts[0]),
          let size = parts.count == 2 ? Int(parts[1]) : bits, (0 ... bits).contains(size) else { return text }
    let family = bits == 32 ? AF_INET : AF_INET6
    var bytes = [UInt8](repeating: 0, count: bits / 8)
    inet_pton(family, parts[0], &bytes)
    for index in bytes.indices {
        let kept = min(max(size - index * 8, 0), 8)
        bytes[index] &= UInt8(truncatingIfNeeded: 0xFF00 >> kept)
    }
    var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
    guard inet_ntop(family, bytes, &buffer, socklen_t(buffer.count)) != nil else { return text }
    return "\(String(cString: buffer))/\(size)"
}

// An address that is routed to the peer
func address(in network: String) -> String? {
    // there is no host to pick in a default route, these are reserved for documentation
    if network.hasSuffix("/0") { return network.contains(":") ? "2001:db8::1" : "192.0.2.1" }
    return network.components(separatedBy: "/").first
}

// WireGuard starts a handshake when there is something to send. This doesn't need the helper, and unlike connecting
// the tunnel again it doesn't interrupt the other peers.
func requestHandshake(with peer: Peer) {
    guard let host = peer.allowedIPs.first.flatMap(address) else { return }
    // port of the discard protocol
    let connection = NWConnection(host: NWEndpoint.Host(host), port: 9, using: .udp)
    connection.start(queue: .main)
    connection.send(content: Data([0]), completion: .contentProcessed { _ in connection.cancel() })
}
