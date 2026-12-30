// Tunnels that route the same networks

import Foundation

struct Overlap: Equatable {
    let network: String
    // the tunnel that routes it as well
    let other: TunnelName
    // Only one tunnel gets the traffic of the same network, the one that was connected first. When it isn't the same,
    // the other tunnel has a smaller part of the network and gets the traffic for that, which works as expected.
    let isSame: Bool
}

extension Tunnel {
    // ponytail: warns for nothing with "Table = off", which has no routes. The helper would have to pass that on.
    private var routes: [String] {
        // wg-quick splits a default route in two halves, some configurations do the same
        return Set(peers.flatMap { $0.allowedIPs }.map(networkAddress)).sorted()
            .map { $0.hasSuffix("/0") ? $0.dropLast() + "1" : $0 }
    }

    func overlaps(with others: [Tunnel]) -> [Overlap] {
        let routes = self.routes
        return others.filter { $0.name != name }.flatMap { other in
            routes.flatMap { route in
                other.routes.compactMap { otherRoute in
                    if route == otherRoute { return Overlap(network: route, other: other.name, isSame: true) }
                    // parts of a default route are expected to be in another tunnel
                    return !route.hasSuffix("/1") && !routes.contains(otherRoute) && isNetwork(otherRoute, within: route)
                        ? Overlap(network: otherRoute, other: other.name, isSame: false) : nil
                }
            }
        }
    }
}

func isNetwork(_ network: String, within larger: String) -> Bool {
    let parts = network.components(separatedBy: "/"), largerParts = larger.components(separatedBy: "/")
    guard parts.count == 2, largerParts.count == 2, let size = Int(parts[1]), let largerSize = Int(largerParts[1]),
          largerSize < size, addressLength(parts[0]) == addressLength(largerParts[0]) else { return false }
    return networkAddress("\(parts[0])/\(largerSize)") == larger
}

// eg: ["home: 10.0.0.0/24, 10.1.0.0/24"], for each of the other tunnels
func overlapSummary(_ overlaps: [Overlap]) -> [String] {
    let names = ["0.0.0.0/1": "all IPv4 traffic", "::/1": "all IPv6 traffic"]
    return Dictionary(grouping: overlaps) { $0.other }.sorted { $0.key < $1.key }.map { other, overlaps in
        let networks = overlaps.map { names[$0.network] ?? $0.network }
        return "\(other): " + networks.prefix(3).joined(separator: ", ")
            + (networks.count > 3 ? " and \(networks.count - 3) more" : "")
    }
}

// returns whether to turn on the tunnel
func acceptOverlaps(_ name: TunnelName, _ overlaps: [Overlap]) -> Bool {
    let same = overlaps.filter { $0.isSame }
    return same.isEmpty || confirm("\(name) overlaps with a tunnel that is on",
        overlapSummary(same).joined(separator: "\n") + "\n\nThis traffic keeps going through the tunnel that is already "
            + "on. To use \(name) for it, turn off the other tunnel first.", button: "Turn On Anyway")
}
