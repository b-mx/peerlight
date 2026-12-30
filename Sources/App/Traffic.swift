// Traffic statistics (RX/TX) for tunnel interfaces: sampling and history

import Foundation

// amount of samples (seconds) of history shown in the chart
let trafficHistoryLength = 60

struct TrafficCounters: Equatable {
    var rx: UInt64
    var tx: UInt64
}

struct TrafficRate: Equatable {
    var rx: Double
    var tx: Double
}

// Traffic totals and rate history of a single interface
struct Traffic {
    private var counters: TrafficCounters
    // counters at the last reset
    private var start = TrafficCounters(rx: 0, tx: 0)
    // bytes per second, oldest first
    private(set) var history: [TrafficRate] = []
    private var lastSample: TimeInterval

    // since the tunnel was connected or the last reset
    var total: TrafficCounters { return TrafficCounters(rx: counters.rx - start.rx, tx: counters.tx - start.tx) }
    var rate: TrafficRate { return history.last ?? TrafficRate(rx: 0, tx: 0) }

    init(_ counters: TrafficCounters, at time: TimeInterval) {
        self.counters = counters
        lastSample = time
    }

    // ponytail: kept in memory, so opening the app again shows the totals since connecting
    mutating func reset() { start = counters }

    mutating func add(_ new: TrafficCounters, at time: TimeInterval) {
        guard new.rx >= counters.rx, new.tx >= counters.tx else {
            // counters went backwards: interface was recreated, its history belongs to a previous connection
            self = Traffic(new, at: time)
            return
        }
        let elapsed = time - lastSample
        guard elapsed > 0 else { return }

        history.append(TrafficRate(rx: Double(new.rx - counters.rx) / elapsed,
                                   tx: Double(new.tx - counters.tx) / elapsed))
        history = Array(history.suffix(trafficHistoryLength))
        counters = new
        lastSample = time
    }
}

typealias InterfaceTraffic = [TunnelInterface: Traffic]

extension Dictionary where Key == TunnelInterface, Value == Traffic {
    // record new counter values, interfaces that are no longer present are forgotten
    mutating func update(with counters: [TunnelInterface: TrafficCounters], at time: TimeInterval) {
        self = filter { counters[$0.key] != nil }
        for (interface, value) in counters {
            self[interface, default: Traffic(value, at: time)].add(value, at: time)
        }
    }
}

// Read byte counters for the given interfaces from the kernel, this does not require root privileges.
// The interface MIB is used because getifaddrs and NET_RT_IFLIST2 return counters truncated to 32 bit (4GB)
// to applications that are not signed by Apple.
func readTrafficCounters(interfaces: Set<TunnelInterface>) -> [TunnelInterface: TrafficCounters] {
    var result = [TunnelInterface: TrafficCounters]()

    for interface in interfaces {
        let index = if_nametoindex(interface)
        guard index != 0 else { continue }

        var mib = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, Int32(index), IFDATA_GENERAL]
        var data = ifmibdata()
        var length = MemoryLayout<ifmibdata>.size
        guard sysctl(&mib, UInt32(mib.count), &data, &length, nil, 0) == 0 else { continue }

        result[interface] = TrafficCounters(rx: data.ifmd_data.ifi_ibytes, tx: data.ifmd_data.ifi_obytes)
    }
    return result
}

func formatBytes(_ bytes: Double) -> String {
    var value = bytes
    for unit in ["B", "KB", "MB", "GB"] {
        // compare the rounded value, to not end up with "1000 KB"
        if value < 999.5 {
            let decimals = unit == "B" || unit == "KB" && value >= 9.95 ? 0 : unit == "GB" ? 2 : 1
            return String(format: "%.\(decimals)f \(unit)", value)
        }
        value /= 1000
    }
    return String(format: "%.2f TB", value)
}
