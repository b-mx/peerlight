// State of tunnels and their peers, using handshakes
//
// An old handshake isn't a problem by itself: WireGuard only does these while there is traffic. So a peer is only
// considered not to respond when WireGuard is sending to it, without a recent handshake as result.

import Foundation

enum PeerState {
    // idle: nothing is being sent, waiting: sending, but too short to know if there is a problem
    case responding, idle, waiting, failing
}

struct PeerHealth {
    fileprivate(set) var state = PeerState.idle
    fileprivate(set) var lastHandshake: Date?
    // nil if not known
    fileprivate(set) var hasPresharedKey: Bool?
    fileprivate var sent = 0.0
    fileprivate var waitingSince: TimeInterval?

    func summary(now: Date) -> String {
        let age = lastHandshake.map { formatDuration(now.timeIntervalSince($0)) }
        switch state {
        case .failing: return age.map { "No handshake for \($0)" } ?? "No handshake yet"
        case .idle: return "Idle"
        case .responding, .waiting: return age.map { "\($0) ago" } ?? "Waiting…"
        }
    }
}

struct TunnelHealth {
    // a session is no longer valid this long after its handshake, new ones are normally made before that
    static let handshakeLifetime: TimeInterval = 180
    // an unanswered handshake is retried every 5 seconds, so allow for lost packets or the network coming back
    static let failingAfter: TimeInterval = 30

    // by allowed IPs, see Peer.id
    private(set) var peers: [String: PeerHealth] = [:]

    // time is used for durations and should not include sleep
    mutating func update(_ status: [String: [Double]], now: Date, time: TimeInterval) {
        var updated: [String: PeerHealth] = [:]
        for (id, values) in status where values.count >= 2 {
            let handshake = values[0], sent = values[1]
            let previous = peers[id]
            var peer = PeerHealth()
            peer.sent = sent
            peer.hasPresharedKey = values.count > 2 ? values[2] > 0 : nil
            peer.lastHandshake = handshake > 0 ? Date(timeIntervalSince1970: handshake) : nil
            if handshake > 0, now.timeIntervalSince1970 - handshake < TunnelHealth.handshakeLifetime {
                peer.state = .responding
            } else {
                let isSending = sent > (previous?.sent ?? (handshake > 0 ? sent : 0))
                peer.waitingSince = previous?.waitingSince ?? (isSending ? time : nil)
                if let waitingSince = peer.waitingSince {
                    peer.state = time - waitingSince >= TunnelHealth.failingAfter ? .failing : .waiting
                }
            }
            updated[id] = peer
        }
        peers = updated
    }
}

enum TunnelState {
    // attention: some of the peers are not responding, failed: none of them are
    case off, connecting, connected, attention, failed

    var hasIssue: Bool { return self == .attention || self == .failed }
}

// Everything there is to show about a tunnel
struct TunnelStatus {
    let tunnel: Tunnel
    // whether the tunnel should be connected, this can differ from what it is
    let isRequested: Bool
    // peers that are not responding first
    let peers: [(peer: Peer, health: PeerHealth?)]
    let state: TunnelState
    // with other tunnels that are connected
    var overlaps: [Overlap] = []
    // when this turns on by itself
    var wiFi: String?

    // requested is nil if there is no pending change
    init(_ tunnel: Tunnel, requested: Bool? = nil, health: TunnelHealth? = nil) {
        var tunnel = tunnel
        // other programs like Rosenpass only give the key to the running tunnel, it isn't in the configuration
        for index in tunnel.peers.indices where tunnel.isConnected {
            guard let hasKey = health?.peers[tunnel.peers[index].id]?.hasPresharedKey else { continue }
            tunnel.peers[index].hasPresharedKey = hasKey
        }
        self.tunnel = tunnel
        isRequested = requested ?? tunnel.isConnected
        let all = tunnel.peers.map { (peer: $0, health: health?.peers[$0.id]) }
        let failing = all.filter { $0.health?.state == .failing }
        peers = failing + all.filter { $0.health?.state != .failing }

        if !tunnel.isConnected {
            state = isRequested ? .connecting : .off
        } else if !failing.isEmpty {
            state = failing.count == all.count ? .failed : .attention
        } else {
            let isWaiting = health == nil || all.contains { $0.health?.state == .waiting }
            let hadHandshake = all.contains { $0.health?.lastHandshake != nil }
            state = isWaiting && !hadHandshake && !all.isEmpty ? .connecting : .connected
        }
    }

    func count(_ state: PeerState) -> Int { return peers.filter { $0.health?.state == state }.count }

    func summary(now: Date) -> String {
        switch state {
        case .off: return "Off"
        case .connecting: return "Connecting…"
        case .connected: return "Connected, \(peers.count) \(peers.count == 1 ? "peer" : "peers")"
        case .attention: return "\(count(.failing)) of \(peers.count) peers not responding"
        case .failed:
            // the most recent one is how long the tunnel hasn't been working
            let latest = peers.max { ($0.health?.lastHandshake ?? .distantPast) < ($1.health?.lastHandshake ?? .distantPast) }
            return latest?.health?.summary(now: now) ?? "No handshake"
        }
    }

    var peerSummary: String {
        let total = peers.count, failing = count(.failing), idle = count(.idle)
        if failing > 0 { return total == 1 ? "Not responding" : "\(failing) of \(total) not responding" }
        if count(.responding) == total { return total == 1 ? "Responding" : "All \(total) responding" }
        return "\(total) \(total == 1 ? "peer" : "peers")" + (idle > 0 ? ", \(idle) idle" : "")
    }
}

// Outlined when every tunnel is off, filled when at least one is connected, and with a dot when a peer needs attention.
// These are template images, macOS gives them the color of the menu bar.
func statusIconName(_ statuses: [TunnelStatus]) -> String {
    if statuses.contains(where: { $0.state.hasIssue }) { return "menubar-attentionTemplate" }
    return statuses.contains { $0.tunnel.isConnected } ? "menubar-connectedTemplate" : "menubar-offTemplate"
}

// Description of the menu bar icon
func statusDescription(_ statuses: [TunnelStatus]) -> String {
    let connected = statuses.filter { $0.tunnel.isConnected }
    if connected.isEmpty { return "Peerlight, off" }
    let failing = connected.reduce(0) { $0 + $1.count(.failing) }
    return "Peerlight, connected to " + connected.map { $0.tunnel.name }.joined(separator: ", ")
        + (failing > 0 ? ", \(failing) \(failing == 1 ? "peer" : "peers") not responding" : "")
}

func formatDuration(_ duration: TimeInterval) -> String {
    let seconds = max(0, Int(duration))
    for (unit, size) in [("d", 86400), ("h", 3600), ("min", 60)] where seconds >= size {
        return "\(seconds / size) \(unit)"
    }
    return "\(seconds) s"
}
