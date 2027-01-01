// Window to manage tunnels, trusted Wi-Fi and settings

import SwiftUI

enum ManagePage: Hashable {
    case tunnel(TunnelName), wiFi, general
}

// When a tunnel is turned on by Peerlight
enum TurnOn: String, CaseIterable {
    case manually = "Manually", atLaunch = "When Peerlight opens"
    case trustedWiFi = "On trusted Wi-Fi", otherWiFi = "On other Wi-Fi"

    var place: WiFiPlace? { return self == .trustedWiFi ? .trusted : self == .otherWiFi ? .other : nil }
}

private extension View {
    // the style of System Settings
    @ViewBuilder func grouped() -> some View {
        if #available(macOS 13, *) {
            formStyle(.grouped)
        } else {
            padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

struct ManageView: View {
    @ObservedObject var model: PanelModel

    // a tunnel can be removed while it is selected
    private var page: ManagePage? {
        if case let .tunnel(name)? = model.page, status(name) == nil { return nil }
        return model.page
    }

    private func status(_ name: TunnelName) -> TunnelStatus? { return model.tunnels.first { $0.tunnel.name == name } }

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 200)
            Divider()
            Group {
                switch page {
                case let .tunnel(name)?: TunnelPage(status: status(name)!, model: model)
                case .wiFi?: WiFiPage(model: model)
                case .general?: GeneralPage(model: model)
                case nil: empty
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 620, minHeight: 380)
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            List(selection: $model.page) {
                Section(header: Text("Tunnels")) {
                    ForEach(model.tunnels, id: \.tunnel.name) { status in
                        HStack(spacing: 8) {
                            Circle().fill(color(status.state)).frame(width: 8, height: 8)
                            Text(status.tunnel.name).lineLimit(1)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibility(label: Text("\(status.tunnel.name), \(status.summary(now: Date()))"))
                        .tag(ManagePage.tunnel(status.tunnel.name))
                    }
                }
                Section(header: Text("Peerlight")) {
                    Label("Trusted Wi-Fi", systemImage: "wifi").tag(ManagePage.wiFi)
                    Label("General", systemImage: "gearshape").tag(ManagePage.general)
                }
            }
            .listStyle(SidebarListStyle())
            Divider()
            HStack {
                Button("Import…") { model.perform(.importConfigurations) }
                Spacer()
                Button("Remove…") { if case let .tunnel(name)? = page { model.perform(.remove(name)) } }
                    .disabled(!canRemove)
            }
            .padding(10)
        }
    }

    // wg-quick needs the configuration to turn a tunnel off
    private var canRemove: Bool {
        guard case let .tunnel(name)? = page else { return false }
        return status(name)?.tunnel.isConnected == false
    }

    private func color(_ state: TunnelState) -> Color {
        switch state {
        case .off: return Color.secondary.opacity(0.4)
        case .connecting: return .orange
        case .connected: return .green
        case .attention, .failed: return .red
        }
    }

    private var empty: some View {
        VStack(spacing: 12) {
            Text(model.tunnels.isEmpty ? "No tunnels yet" : "Select a tunnel").font(.title2)
            if model.tunnels.isEmpty {
                Text("Import configuration files, or a ZIP file exported by the WireGuard app.")
                    .foregroundColor(.secondary).multilineTextAlignment(.center)
                Button("Import…") { model.perform(.importConfigurations) }
            }
        }
        .padding()
    }
}

private struct Row<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
            Spacer(minLength: 20)
            content
        }
    }
}

private struct TunnelPage: View {
    let status: TunnelStatus
    let model: PanelModel

    private var name: TunnelName { return status.tunnel.name }
    private var isMissingKey: Bool { return status.tunnel.peers.contains { !$0.hasPresharedKey } }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { status.isRequested }, set: { model.perform(.setTunnel(name, connected: $0)) })) {
                    Text(name).font(.headline)
                    Text(status.summary(now: Date())).font(.subheadline)
                        .foregroundColor(status.state.hasIssue ? .red : .secondary)
                }
                .toggleStyle(SwitchToggleStyle())
                Picker("Turn on", selection: Binding(get: { model.turnOn[name] ?? .manually },
                                                     set: { model.perform(.setTurnOn(name, $0)) })) {
                    ForEach(TurnOn.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            }
            Section {
                Row("Address") { value(status.tunnel.addresses) }
                Row(status.peers.count == 1 ? "Endpoint" : "Endpoints") {
                    value(status.tunnel.peers.map { $0.endpoint ?? "No endpoint" })
                }
                if !status.tunnel.peers.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Row("Preshared key") { value(presharedKeySummary(status.tunnel.peers), isMissingKey ? Theme.notice : .secondary) }
                        if isMissingKey {
                            HStack {
                                Text("Protects against future quantum computers.").foregroundColor(.secondary)
                                Spacer()
                                Link("Learn more", destination: URL(string: "https://github.com/b-mx/peerlight#preshared-keys")!)
                            }
                            .font(.subheadline)
                        }
                    }
                }
                Row("Configuration") { Button("Edit…") { model.perform(.edit(name, endpoint: nil)) } }
            }
        }
        .grouped()
    }

    private func value(_ lines: [String], _ color: Color = .secondary) -> some View {
        Text(lines.joined(separator: "\n")).foregroundColor(color).multilineTextAlignment(.trailing)
    }
}

private struct WiFiPage: View {
    @ObservedObject var model: PanelModel

    private var others: [String] { return model.trustedWiFi.filter { $0 != model.network?.name }.sorted() }

    var body: some View {
        Form {
            Section {
                if !model.isWiFiAuthorized {
                    Row("Peerlight can't see which Wi-Fi you use") {
                        Button("Allow…") { model.perform(.authorizeWiFi) }
                    }
                } else if let network = model.network {
                    Toggle(isOn: Binding(get: { network.place(trusted: model.trustedWiFi) == .trusted },
                                         set: { model.perform(.setTrusted(network.name, $0)) })) {
                        Text(network.name)
                        Text(network.hasPassword ? "Connected" : "Has no secure password, so anyone can copy it")
                            .font(.subheadline).foregroundColor(.secondary)
                    }
                    .toggleStyle(SwitchToggleStyle()).disabled(!network.hasPassword)
                } else {
                    Text("Not connected to Wi-Fi").foregroundColor(.secondary)
                }
                ForEach(others, id: \.self) { name in
                    Row(name) { Button("Remove") { model.perform(.setTrusted(name, false)) } }
                }
            }
            Section {
                Text("Trust networks like the one at home. Tunnels can turn on when you are on a trusted network, or "
                    + "when you are on any other. Choose this for each tunnel.")
                    .font(.subheadline).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .grouped()
    }
}

private struct GeneralPage: View {
    @ObservedObject var model: PanelModel
    @AppStorage(Setting.showPeers) private var showPeers = true
    @AppStorage(Setting.systemColors) private var systemColors = false
    @AppStorage(Setting.notifyAboutOutages) private var notifyAboutOutages = true
    @AppStorage(Setting.checkForUpdates) private var checkForUpdates = true
    @ViewState private var opensAtLogin = false

    var body: some View {
        Form {
            Section {
                if #available(macOS 13, *) {
                    Toggle("Open at login", isOn: Binding(get: { opensAtLogin }, set: { opensAtLogin = setOpenAtLogin($0) }))
                        // can also be changed in System Settings
                        .onAppear { opensAtLogin = isOpenAtLogin }
                }
                Toggle("Notify when a tunnel stops responding", isOn: $notifyAboutOutages)
                Toggle("Show peers of open tunnels", isOn: $showPeers)
                Toggle("Use standard macOS colors", isOn: $systemColors)
            }
            Section {
                Toggle("Check for updates once a day", isOn: $checkForUpdates)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Version \(installedVersion)")
                        if let commit = sourceCommit {
                            Text("Built from source (\(commit))").font(.subheadline).foregroundColor(.secondary)
                        }
                    }
                    Spacer()
                    Button(model.update.map { "Update to \($0)…" } ?? "Check Now") { model.perform(.checkForUpdates) }
                }
                Row("Website") { Link("github.com/b-mx/peerlight", destination: URL(string: "https://github.com/b-mx/peerlight")!) }
            }
        }
        .toggleStyle(SwitchToggleStyle())
        .grouped()
    }
}

func manageWindow(_ model: PanelModel) -> NSWindow {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 660, height: 420),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    window.title = "Peerlight"
    window.contentView = NSHostingView(rootView: ManageView(model: model))
    window.isReleasedWhenClosed = false
    window.center()
    return window
}
