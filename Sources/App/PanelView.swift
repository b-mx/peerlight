// Contents of the panel that opens from the menu bar icon

import SwiftUI

enum PanelAction {
    case setTunnel(TunnelName, connected: Bool)
    // show or hide the details
    case setOpen(TunnelName, Bool)
    // endpoint is the part of the configuration to select
    case edit(TunnelName, endpoint: String?)
    case retry(TunnelName, Peer)
    case resetTraffic(TunnelName)
    case importConfigurations, manageTunnels, installInstructions, checkForUpdates, settings, about, quit
}

class PanelModel: ObservableObject {
    @Published var tunnels: [TunnelStatus] = []
    @Published var traffic = InterfaceTraffic()
    @Published var isWireGuardInstalled = true
    // newer version that can be installed
    @Published var update: String?
    // tunnels that show their details
    @Published var openTunnels: [TunnelName] = []
    @Published var maxHeight: CGFloat = 800
    var perform: (PanelAction) -> Void = { _ in }
    var onResize: (CGSize) -> Void = { _ in }
}

private extension View {
    func onSizeChange(_ action: @escaping (CGSize) -> Void) -> some View {
        return background(GeometryReader { geometry in
            Color.clear.onAppear { action(geometry.size) }.onChange(of: geometry.size, perform: action)
        })
    }
}

struct PanelView: View {
    static let width: CGFloat = 320
    @ObservedObject var model: PanelModel
    @ViewState private var tunnelsHeight: CGFloat = 0
    @ViewState private var commandsHeight: CGFloat = 0
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // the tunnels scroll if they don't fit on the screen, commands stay in place
            ScrollView(.vertical, showsIndicators: tunnelsHeight > availableHeight) {
                tunnels.onSizeChange { tunnelsHeight = $0.height }
            }
            .frame(height: min(tunnelsHeight, availableHeight))
            commands.onSizeChange { commandsHeight = $0.height }
        }
        .padding(4)
        .frame(width: PanelView.width)
        .fixedSize()
        .onSizeChange { model.onResize($0) }
        .font(.system(size: 13))
        .foregroundColor(Theme.ink)
        .background(reduceTransparency ? Theme.surfaceRaised : Theme.material)
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.panelBorder))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var availableHeight: CGFloat { return max(100, model.maxHeight - commandsHeight - 8) }

    private var tunnels: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Tunnels").font(.system(size: 11, weight: .semibold)).foregroundColor(Theme.inkMuted)
                .padding(EdgeInsets(top: 8, leading: 12, bottom: 4, trailing: 12))
                .accessibility(addTraits: .isHeader)
            if model.tunnels.isEmpty {
                Text("No tunnels yet").foregroundColor(Theme.inkMuted).padding(.horizontal, 12).frame(height: 32)
            }
            ForEach(model.tunnels, id: \.tunnel.name) { status in
                TunnelView(status: status, traffic: status.tunnel.interface.flatMap { model.traffic[$0] },
                           isOpen: model.openTunnels.contains(status.tunnel.name), perform: model.perform)
                    // keep open tunnels apart
                    .padding(.bottom, model.openTunnels.contains(status.tunnel.name) ? 4 : 0)
            }
        }
        // leaves room for a scroll bar that is always visible
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var commands: some View {
        VStack(spacing: 0) {
            divider
            if !model.isWireGuardInstalled {
                CommandView(title: "WireGuard tools not found…") { model.perform(.installInstructions) }
            }
            CommandView(title: "Import configuration…") { model.perform(.importConfigurations) }
            if !model.tunnels.isEmpty {
                CommandView(title: "Manage tunnels", hasSubmenu: true) { model.perform(.manageTunnels) }
            }
            divider
            CommandView(title: model.update.map { "Update to \($0)…" } ?? "Check for updates…",
                        isHighlighted: model.update != nil) { model.perform(.checkForUpdates) }
            CommandView(title: "Settings…", shortcut: ",") { model.perform(.settings) }
            CommandView(title: "About Peerlight") { model.perform(.about) }
            CommandView(title: "Quit Peerlight", shortcut: "q") { model.perform(.quit) }
        }
    }

    private var divider: some View {
        Rectangle().fill(Theme.ink.opacity(0.14)).frame(height: 1).padding(.vertical, 4).padding(.horizontal, 12)
    }
}

private struct CommandView: View {
    let title: String
    var shortcut: Character?
    var hasSubmenu = false
    var isHighlighted = false
    let action: () -> Void
    @ViewState private var isHovered = false

    var body: some View {
        if let shortcut = shortcut {
            button.keyboardShortcut(KeyEquivalent(shortcut))
        } else {
            button
        }
    }

    private var button: some View {
        Button(action: action) {
            HStack {
                if isHighlighted { Image(systemName: "arrow.up.circle.fill") }
                Text(title).fontWeight(isHighlighted ? .semibold : .regular)
                Spacer()
                if let shortcut = shortcut {
                    Text("⌘\(String(shortcut).uppercased())").foregroundColor(isHovered ? .white : Theme.inkMuted)
                }
                if hasSubmenu { Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)) }
            }
            .foregroundColor(isHovered ? .white : isHighlighted ? Theme.accentText : Theme.ink)
            .padding(.horizontal, 12).frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 10).fill(isHovered ? Theme.accent : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
        .onHover { isHovered = $0 }
    }
}

// A row that opens in place to show the details
private struct TunnelView: View {
    let status: TunnelStatus
    let traffic: Traffic?
    let isOpen: Bool
    let perform: (PanelAction) -> Void
    @ViewState private var isHovered = false

    private var name: TunnelName { return status.tunnel.name }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Button(action: { perform(.setOpen(name, !isOpen)) }) { row }
                    .buttonStyle(PlainButtonStyle())
                    .accessibility(hint: Text(isOpen ? "Hides details" : "Shows details"))
                TunnelSwitch(name: name, isOn: status.isRequested) {
                    perform(.setTunnel(name, connected: !status.isRequested))
                }
            }
            .padding(.horizontal, 12).frame(height: 44)
            if isOpen { TunnelDetails(status: status, traffic: traffic, perform: perform) }
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(isOpen || isHovered ? Theme.materialHover : Color.clear))
        .onHover { isHovered = $0 }
    }

    private var row: some View {
        HStack(spacing: 12) {
            StatusLamp(state: status.state)
            VStack(alignment: .leading, spacing: 0) {
                Text(name).fontWeight(.semibold).lineLimit(1).frame(height: 18)
                Text(status.summary(now: Date())).font(.system(size: 11)).lineLimit(1).frame(height: 14)
                    .foregroundColor(status.state.hasIssue ? Theme.danger : Theme.inkMuted)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                .foregroundColor(Theme.inkMuted)
                .rotationEffect(.degrees(isOpen ? 90 : 0))
        }
        .frame(height: 44).contentShape(Rectangle())
    }
}
