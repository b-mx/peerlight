// What an open tunnel shows in the panel: traffic, peers and the interface

import SwiftUI

private let code = Font.system(size: 11, design: .monospaced)

private extension View {
    @ViewBuilder func selectable() -> some View {
        if #available(macOS 12, *) { textSelection(.enabled) } else { self }
    }
}

struct TunnelDetails: View {
    let status: TunnelStatus
    let traffic: Traffic?
    let perform: (PanelAction) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch status.state {
            case .off: note("No traffic while this tunnel is off.")
            case .connecting: note("Waiting for the first handshake.")
            case .connected, .attention, .failed:
                if let traffic = traffic {
                    trafficHeader
                    TrafficChart(traffic: traffic)
                }
                if !status.peers.isEmpty, UserDefaults.standard.bool(forKey: Setting.showPeers) { PeerList(status: status, perform: perform).padding(.top, 8) }
            }
            ForEach(overlapSummary(status.overlaps.filter { $0.isSame }), id: \.self) {
                extra("Also in \($0). Only one tunnel gets this traffic.", Theme.danger)
            }
            ForEach(overlapSummary(status.overlaps.filter { !$0.isSame }), id: \.self) {
                extra("Goes through \($0)", Theme.inkMuted)
            }
            if let wiFi = status.wiFi { extra(wiFi, Theme.inkMuted) }
            HStack(spacing: 12) {
                Text(([status.tunnel.interface].compactMap { $0 } + status.tunnel.addresses).joined(separator: ", "))
                    .font(code).foregroundColor(Theme.inkMuted).selectable()
                Spacer(minLength: 0)
                Button("Edit tunnel…") { perform(.manage(.tunnel(status.tunnel.name))) }
                    .buttonStyle(PlainButtonStyle()).foregroundColor(Theme.accentText).fixedSize()
            }
            .frame(minHeight: 24).padding(.top, 4)
        }
        .padding(EdgeInsets(top: 4, leading: 12, bottom: 8, trailing: 12))
    }

    private var trafficHeader: some View {
        HStack {
            Text("Traffic").fontWeight(.semibold).accessibility(addTraits: .isHeader)
            Spacer()
            Button(action: { perform(.resetTraffic(status.tunnel.name)) }) {
                Image(systemName: "arrow.counterclockwise").font(.system(size: 11, weight: .semibold))
                    .frame(width: 20, height: 20, alignment: .trailing).contentShape(Rectangle())
            }
            .buttonStyle(PlainButtonStyle()).help("Reset totals")
            .accessibility(label: Text("Reset traffic totals of \(status.tunnel.name)"))
        }
        .font(.system(size: 11)).foregroundColor(Theme.inkMuted).frame(height: 20)
    }

    private func extra(_ text: String, _ color: Color) -> some View {
        Text(text).font(.system(size: 11)).foregroundColor(color)
            .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
    }

    private func note(_ text: String) -> some View {
        Text(text).foregroundColor(Theme.inkMuted).padding(.top, 4).padding(.bottom, 8)
    }
}

// MARK: Peers

private struct PeerList: View {
    let status: TunnelStatus
    let perform: (PanelAction) -> Void
    @ViewState private var showAll = false

    // with many peers only show those with a problem and some others
    private var visible: Int {
        return showAll || status.peers.count <= 5 ? status.peers.count
            : min(status.peers.count, status.count(.failing) + 3)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Peers").fontWeight(.semibold).accessibility(addTraits: .isHeader)
                Spacer()
                Text(status.peerSummary)
            }
            .font(.system(size: 11)).foregroundColor(Theme.inkMuted).frame(height: 20)

            ForEach(0 ..< visible, id: \.self) { index in
                let (peer, health) = status.peers[index]
                if health?.state == .failing {
                    FailingPeerView(name: status.tunnel.name, peer: peer, health: health!, perform: perform)
                } else {
                    PeerView(name: status.tunnel.name, peer: peer, health: health, perform: perform)
                }
            }
            if visible < status.peers.count {
                Button("Show \(status.peers.count - visible) more") { showAll = true }
                    .buttonStyle(PlainButtonStyle()).foregroundColor(Theme.accentText)
                    .padding(.leading, 22).frame(height: 24)
            }
        }
    }
}

private extension Peer {
    var title: String { return endpoint ?? "No endpoint" }
    var subtitle: String { return allowedIPs.joined(separator: ", ") }
}

private struct PeerView: View {
    let name: TunnelName
    let peer: Peer
    let health: PeerHealth?
    let perform: (PanelAction) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            mark.frame(width: 14, height: 16)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 8) {
                    Text(peer.title).font(.system(size: 12, design: .monospaced)).selectable()
                    Spacer(minLength: 0)
                    Text(health?.summary(now: Date()) ?? "").font(Font.system(size: 11).monospacedDigit())
                        .foregroundColor(Theme.inkMuted).fixedSize()
                }
                .frame(minHeight: 16)
                HStack(alignment: .top, spacing: 8) {
                    Text(peer.subtitle).font(code).selectable()
                    Spacer(minLength: 0)
                    if !peer.hasPresharedKey {
                        Button("No preshared key") { perform(.manage(.tunnel(name))) }
                            .buttonStyle(PlainButtonStyle()).font(.system(size: 11)).foregroundColor(Theme.notice).fixedSize()
                            .help("A preshared key protects against future quantum computers. Click for more.")
                    }
                }
                .foregroundColor(Theme.inkMuted)
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var mark: some View {
        if health?.state == .responding {
            Circle().fill(Theme.online).frame(width: 7, height: 7)
        } else {
            Circle().strokeBorder(Theme.inkMuted, lineWidth: 1.5).frame(width: 7, height: 7)
        }
    }
}

private struct FailingPeerView: View {
    let name: TunnelName
    let peer: Peer
    let health: PeerHealth
    let perform: (PanelAction) -> Void
    @ViewState private var isTrying = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text("!").font(.system(size: 10, weight: .bold)).foregroundColor(Theme.onDanger)
                .frame(width: 14, height: 14).background(Circle().fill(Theme.danger)).padding(.top, 1)
                .accessibility(hidden: true)
            VStack(alignment: .leading, spacing: 0) {
                Text(peer.title).font(.system(size: 12, weight: .semibold, design: .monospaced)).selectable()
                    .frame(minHeight: 16)
                HStack(spacing: 8) {
                    Text(peer.subtitle).font(code).selectable()
                    Spacer(minLength: 0)
                    Text(isTrying ? "Trying…" : health.summary(now: Date()))
                        .font(.system(size: 11, weight: .semibold)).foregroundColor(Theme.danger).fixedSize()
                }
                .frame(minHeight: 16)
                Text("Check that this endpoint is online and that its UDP port is open.")
                    .font(.system(size: 11)).fixedSize(horizontal: false, vertical: true).padding(.vertical, 4)
                HStack(spacing: 8) {
                    Button("Try again", action: retry).disabled(isTrying)
                    Button("Edit peer…") { perform(.edit(name, endpoint: peer.endpoint)) }
                }
                .buttonStyle(SmallButtonStyle()).padding(.top, 4)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).fill(Theme.dangerSoft))
        .padding(.horizontal, -8).padding(.bottom, 4)
    }

    private func retry() {
        perform(.retry(name, peer))
        isTrying = true
        // long enough for a handshake, and to notice it
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { isTrying = false }
    }
}

// MARK: Traffic

// Rate and total for RX/TX, with a chart of recent rates. RX is drawn above the baseline and TX below it, both on
// the same scale. Pointing at the chart shows the rates of that second.
private struct TrafficChart: View {
    let traffic: Traffic
    // seconds ago
    @ViewState private var selected: Int?

    private var rate: TrafficRate {
        guard let selected = selected else { return traffic.rate }
        let index = traffic.history.count - 1 - selected
        return index >= 0 ? traffic.history[index] : TrafficRate(rx: 0, tx: 0)
    }

    private var peak: Double { return traffic.history.reduce(0) { max($0, $1.rx, $1.tx) } }

    var body: some View {
        VStack(spacing: 0) {
            row("↓ RX", Theme.received, rate.rx, traffic.total.rx)
            row("↑ TX", Theme.sent, rate.tx, traffic.total.tx)
            chart.frame(height: 48).padding(.top, 4)
            HStack {
                Text(selected.map { $0 == 0 ? "Now" : "\($0) s ago" } ?? "Last \(trafficHistoryLength) s")
                Spacer()
                Text("Peak \(formatBytes(peak))/s")
            }
            .font(Font.system(size: 11).monospacedDigit()).foregroundColor(Theme.inkMuted).frame(height: 14)
        }
        .accessibilityElement(children: .ignore)
        .accessibility(label: Text("Traffic over the last \(trafficHistoryLength) seconds"))
        .accessibility(value: Text("RX is \(formatBytes(rate.rx))/s, \(formatBytes(Double(traffic.total.rx))) total. "
                + "TX is \(formatBytes(rate.tx))/s, \(formatBytes(Double(traffic.total.tx))) total. "
                + "Peak \(formatBytes(peak))/s."))
    }

    private func row(_ label: String, _ color: Color, _ rate: Double, _ total: UInt64) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 4, height: 10)
            Text(label).foregroundColor(Theme.inkMuted).frame(width: 38, alignment: .leading)
            Text("\(formatBytes(rate))/s").fontWeight(.semibold)
            Spacer()
            Text("\(formatBytes(Double(total))) total").foregroundColor(Theme.inkMuted)
        }
        .font(Font.system(size: 13).monospacedDigit()).frame(height: 20)
    }

    private var chart: some View {
        GeometryReader { geometry in
            let step = geometry.size.width / CGFloat(trafficHistoryLength)
            ZStack(alignment: .topLeading) {
                bars(in: geometry.size) { ($0.rx, true) }.fill(Theme.received)
                bars(in: geometry.size) { ($0.tx, false) }.fill(Theme.sent)
                Rectangle().fill(Theme.ink.opacity(0.3)).frame(height: 1).offset(y: geometry.size.height / 2 - 0.5)
                if let selected = selected {
                    Rectangle().fill(Theme.ink).frame(width: 1)
                        .offset(x: geometry.size.width - (CGFloat(selected) + 0.5) * step)
                }
            }
            .contentShape(Rectangle())
            .onPoint { x in
                selected = x.map { min(trafficHistoryLength - 1, max(0, Int((geometry.size.width - $0) / step))) }
            }
        }
    }

    // one bar per second, most recent on the right
    private func bars(in size: CGSize, _ value: (TrafficRate) -> (Double, isUp: Bool)) -> Path {
        let step = size.width / CGFloat(trafficHistoryLength), middle = size.height / 2
        var path = Path()
        for (age, rate) in traffic.history.reversed().enumerated() {
            let (bytes, isUp) = value(rate)
            guard bytes > 0 else { continue }
            let height = max(1, CGFloat(bytes / peak) * (middle - 1))
            path.addRect(CGRect(x: size.width - (CGFloat(age) + 0.82) * step, y: isUp ? middle - height : middle,
                                width: step * 0.64, height: height))
        }
        return path
    }
}

private extension View {
    // horizontal position of the pointer, nil when it leaves
    @ViewBuilder func onPoint(_ action: @escaping (CGFloat?) -> Void) -> some View {
        if #available(macOS 13, *) {
            onContinuousHover {
                if case let .active(location) = $0 { action(location.x) } else { action(nil) }
            }
        } else {
            self
        }
    }
}
