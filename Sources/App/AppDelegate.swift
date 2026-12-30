// Application logic: keeps track of tunnels and handles the panel

import Cocoa
import Network
import UserNotifications

class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let badge = BadgeView()
    private let model = PanelModel()
    private var panel: Panel?
    private var panelClosedAt: TimeInterval = 0
    private let helper = HelperClient()
    private var settings: NSWindow?

    // state, only accessed from the main thread
    private(set) var tunnels: [Tunnel] = []
    private(set) var configurationDirectories: [String] = []
    private var health: [TunnelInterface: TunnelHealth] = [:]
    private var overlaps: [TunnelName: [Overlap]] = [:]
    private var outages: [TunnelName: Outage] = [:]
    private var mutedUntil: [TunnelName: Date] = [:]
    private let network = NWPathMonitor()
    private var networkChange: DispatchWorkItem?
    // changes that are in progress
    private var requested: [TunnelName: Bool] = [:]

    // names of tunnels that are connected when the app starts
    var connectAtLaunch: [TunnelName] {
        get { return UserDefaults.standard.stringArray(forKey: Setting.connectAtLaunch) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: Setting.connectAtLaunch) }
    }

    // names of tunnels that show their details in the panel
    var openTunnels: [TunnelName] {
        get { return UserDefaults.standard.stringArray(forKey: Setting.openTunnels) ?? [] }
        set {
            UserDefaults.standard.set(newValue, forKey: Setting.openTunnels)
            model.openTunnels = newValue
        }
    }

    func applicationDidFinishLaunching(_: Notification) {
        UserDefaults.standard.register(defaults: Setting.defaults)
        NSApp.mainMenu = mainMenu()

        model.perform = { [weak self] action in
            // dialogs should not block the button that was clicked
            DispatchQueue.main.async { self?.perform(action) }
        }
        if let button = statusItem.button {
            badge.frame = button.bounds
            badge.autoresizingMask = [.width, .height]
            button.addSubview(badge)
        }
        statusItem.button?.action = #selector(togglePanel)
        statusItem.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        update()

        // needs to be set before launching is done, as a click on a notification can open the app
        UNUserNotificationCenter.current().delegate = self
        NotificationAction.register()
        model.update = availableUpdate
        checkForUpdatesIfDue()
        let timer = Timer(timeInterval: 60 * 60, repeats: true) { [weak self] _ in self?.checkForUpdatesIfDue() }
        RunLoop.main.add(timer, forMode: .common)

        helper.onStateChanged = { [weak self] in self?.updateState() }
        helper.isUpToDate { $0 ? self.updateState { self.offerSetup(); self.start() } : self.installHelper() }
    }

    private func installHelper() {
        let isUpdate = FileManager.default.fileExists(atPath: "/Library/PrivilegedHelperTools/" + HelperConstants.label)
        let answer = isUpdate
            ? showAlert("Peerlight needs to update its helper", "The new helper is safer: it uses copies of the "
                + "WireGuard tools, and moves your tunnels to \(HelperConstants.configurations), where other programs "
                + "can't change them. macOS asks for your password.", buttons: ["Update Helper", "Quit"])
            : showAlert("Peerlight needs a helper to connect tunnels", "WireGuard needs administrator privileges to "
                + "connect. macOS asks for your password to install a helper for this, after that you can connect "
                + "without a password. Existing tunnels move to \(HelperConstants.configurations), where other "
                + "programs can't change them.", buttons: ["Install Helper", "Quit"])
        guard answer == 0 else { return NSApp.terminate(nil) }

        guard attempt("Failed to install the helper", { try helper.install() }) else { return installHelper() }
        helper.isUpToDate {
            if $0 { return self.start() }
            showAlert("The helper does not respond", "Check if Peerlight is allowed to run in the background in "
                + "System Settings > General > Login Items & Extensions, and open Peerlight again.")
            NSApp.terminate(nil)
        }
    }

    // the tools or configurations changed outside of Peerlight
    private func offerSetup() {
        let locations = SetupLocations()
        let unprotected = locations.unprotectedTunnels(besides: tunnels.map { $0.name })
        var reasons: [String] = []
        if locations.hasOutdatedTools {
            reasons.append("The WireGuard tools changed. Peerlight keeps using its own copy until you update that.")
        }
        if !unprotected.isEmpty {
            reasons.append("Other programs could change these tunnels, so Peerlight doesn't use them until they are moved "
                + "to \(HelperConstants.configurations): \(unprotected.joined(separator: ", "))")
        }
        guard !reasons.isEmpty, showAlert("Peerlight needs your permission", reasons.joined(separator: "\n\n")
            + "\n\nOnly continue if you made these changes, for example with Homebrew. macOS asks for your password.",
            buttons: ["Continue", "Later"]) == 0 else { return }
        attempt("Failed to update") { try runPrivileged(setupScript(), prompt: "Peerlight wants to update its WireGuard tools.") }
    }

    // called once the helper is available
    private func start() {
        updateState {
            for tunnel in self.tunnels where !tunnel.isConnected && self.connectAtLaunch.contains(tunnel.name) {
                self.setTunnel(tunnel.name, connected: true)
            }
        }
        // continuously sample traffic so the chart has history when the panel is opened,
        // common mode is required to keep updating while a menu is open
        for timer in [
            Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.updateTraffic() },
            Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.updateHealth() },
        ] {
            timer.tolerance = 0.1
            RunLoop.main.add(timer, forMode: .common)
        }
        // also happens after sleep. Changes come in bursts, and DNS needs a moment to work again.
        network.pathUpdateHandler = { [weak self] path in
            self?.networkChange?.cancel()
            guard path.status == .satisfied else { return }
            let change = DispatchWorkItem { self?.refreshEndpoints() }
            self?.networkChange = change
            DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: change)
        }
        network.start(queue: .main)
    }

    func updateState(completion: (() -> Void)? = nil) {
        helper.call { $0.getState { tunnels, directories, installed in
            DispatchQueue.main.async {
                self.tunnels = tunnels.map { name, values in
                    Tunnel(name: name, interface: values[0].isEmpty ? nil : values[0], configuration: values[1])
                }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                let connected = self.tunnels.filter { $0.isConnected }
                self.overlaps = Dictionary(uniqueKeysWithValues: connected.map { ($0.name, $0.overlaps(with: connected)) })
                self.configurationDirectories = directories
                self.model.isWireGuardInstalled = installed
                completion?()
                self.updateHealth()
                self.update()
            }
        } }
    }

    private func updateTraffic() {
        let interfaces = Set(tunnels.compactMap { $0.interface })
        model.traffic.update(with: readTrafficCounters(interfaces: interfaces), at: ProcessInfo.processInfo.systemUptime)
        // also updates the time since the last handshake
        if panel != nil { update() }
    }

    private func updateHealth() {
        guard tunnels.contains(where: { $0.isConnected }) else {
            health = [:]
            update()
            return recover()
        }
        helper.call { $0.getPeerStatus { status in
            DispatchQueue.main.async {
                let interfaces = Set(self.tunnels.compactMap { $0.interface })
                self.health = self.health.filter { interfaces.contains($0.key) }
                for (interface, peers) in status where interfaces.contains(interface) {
                    self.health[interface, default: TunnelHealth()]
                        .update(peers, now: Date(), time: ProcessInfo.processInfo.systemUptime)
                }
                self.update()
                self.recover()
            }
        } }
    }

    // MARK: Recovery

    // The helper only does this for peers without a recent handshake. This doesn't request handshakes, as that would
    // make a tunnel that isn't used look like it has a problem.
    private func refreshEndpoints() {
        for tunnel in tunnels where tunnel.isConnected { helper.call { $0.refreshEndpoints(of: tunnel.name) {} } }
    }

    private func retry(_ name: TunnelName, _ peers: [Peer]) {
        helper.call { $0.refreshEndpoints(of: name) { DispatchQueue.main.async { peers.forEach(requestHandshake) } } }
    }

    private func recover() {
        let time = ProcessInfo.processInfo.systemUptime
        let failing = model.tunnels.filter { $0.isRequested && $0.state.hasIssue }
        for name in outages.keys where !failing.contains(where: { $0.tunnel.name == name }) {
            outages[name] = nil
            UNUserNotificationCenter.current()
                .removeDeliveredNotifications(withIdentifiers: [NotificationAction.identifier(for: name)])
        }
        for status in failing {
            let name = status.tunnel.name
            var outage = outages[name] ?? Outage(at: time)
            if outage.shouldAttempt(at: time) {
                retry(name, status.peers.filter { $0.health?.state == .failing }.map { $0.peer })
            }
            if UserDefaults.standard.bool(forKey: Setting.notifyAboutOutages),
               mutedUntil[name] ?? .distantPast <= Date(), outage.shouldReport(at: time)
            {
                let (title, body) = outageDescription(status)
                notify(NotificationAction.identifier(for: name), title: title, body: body,
                       category: NotificationAction.category)
            }
            outages[name] = outage
        }
    }

    // show the current state in the menu bar and the panel
    private func update() {
        let statuses = tunnels.map { tunnel -> TunnelStatus in
            var status = TunnelStatus(tunnel, requested: requested[tunnel.name],
                                      health: tunnel.interface.flatMap { health[$0] })
            status.overlaps = overlaps[tunnel.name] ?? []
            return status
        }
        // no reminder in the menu bar for those who turned the checks off
        let update = UserDefaults.standard.bool(forKey: Setting.checkForUpdates) ? availableUpdate : nil
        let description = statusDescription(statuses) + (update.map { ", update to \($0) available" } ?? "")
        badge.badge = Badge(hasIssue: statuses.contains { $0.state.hasIssue }, hasUpdate: update != nil)
        statusItem.button?.image = menuBarIcon(statusIconName(statuses), badge: badge.badge)
        statusItem.button?.toolTip = description
        statusItem.button?.setAccessibilityLabel(description)

        model.tunnels = statuses
    }

    private func setTunnel(_ name: TunnelName, connected: Bool) {
        func fail(_ message: String) {
            DispatchQueue.main.async {
                self.requested[name] = nil
                self.update()
                showAlert("Failed to turn \(connected ? "on" : "off") \(name)", message)
            }
        }
        requested[name] = connected
        update()
        helper.call(onError: { fail($0.localizedDescription) }, {
            $0.setTunnel(name, connected: connected) { error in
                if let error = error { return fail(error) }
                DispatchQueue.main.async { self.updateState { self.requested[name] = nil } }
            }
        })
    }

    // MARK: Updates

    private var availableUpdate: String? {
        return UserDefaults.standard.string(forKey: Setting.latestVersion)
            .flatMap { isNewer($0, than: installedVersion) ? $0 : nil }
    }

    private func fetchUpdate(completion: @escaping (Error?) -> Void) {
        fetchLatestVersion { result in
            switch result {
            case let .success(version):
                UserDefaults.standard.set(Date(), forKey: Setting.lastUpdateCheck)
                UserDefaults.standard.set(version, forKey: Setting.latestVersion)
                self.model.update = self.availableUpdate
                self.update()
                completion(nil)
            case let .failure(error): completion(error)
            }
        }
    }

    // failures are not reported but tried again after an hour, notifies once about each version
    private func checkForUpdatesIfDue() {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: Setting.checkForUpdates),
              isUpdateCheckDue(last: defaults.object(forKey: Setting.lastUpdateCheck) as? Date, now: Date()) else { return }
        fetchUpdate { _ in
            guard let version = self.availableUpdate,
                  version != defaults.string(forKey: Setting.notifiedVersion) else { return }
            defaults.set(version, forKey: Setting.notifiedVersion)
            notifyAboutUpdate(version)
        }
    }

    private func checkForUpdates() {
        if let version = availableUpdate { return showUpdate(version) }
        fetchUpdate { error in
            if let error = error {
                showAlert("Failed to check for updates", error.localizedDescription)
            } else if let version = self.availableUpdate {
                showUpdate(version)
            } else {
                showAlert("Peerlight is up to date", "Version \(installedVersion) is the latest version.")
            }
        }
    }

    func userNotificationCenter(_: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        completionHandler()
        let name = NotificationAction.tunnel(from: response.notification.request.identifier)
        let action = response.actionIdentifier
        DispatchQueue.main.async {
            guard let name = name else { return self.checkForUpdates() }
            if action == NotificationAction.mute {
                self.mutedUntil[name] = Date() + 60 * 60
                self.outages[name]?.remindLater()
            } else {
                self.openTunnels = self.openTunnels.filter { $0 != name } + [name]
                if self.panel == nil { self.openPanel() }
            }
        }
    }

    // also show notifications while a window of Peerlight is open
    func userNotificationCenter(_: UNUserNotificationCenter, willPresent _: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }

    // MARK: Panel

    @objc private func togglePanel() {
        if let panel = panel { return panel.close() }
        // the click on the icon might already have closed it
        if ProcessInfo.processInfo.systemUptime - panelClosedAt > 0.2 { openPanel() }
    }

    private func openPanel() {
        guard let window = statusItem.button?.window, let screen = window.screen else { return }

        update()
        // tunnels stay open or closed the way they were left
        model.openTunnels = openTunnels
        let panel = Panel(model: model, anchor: window.frame, screen: screen) { [weak self] in
            self?.panel = nil
            self?.panelClosedAt = ProcessInfo.processInfo.systemUptime
            self?.statusItem.button?.highlight(false)
        }
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
        // after the button is done handling the click
        DispatchQueue.main.async { self.statusItem.button?.highlight(self.panel != nil) }
    }

    private func perform(_ action: PanelAction) {
        func closePanel(_ then: () -> Void) {
            panel?.close()
            then()
        }
        switch action {
        case let .setTunnel(name, connected):
            let others = tunnels.filter { requested[$0.name] ?? $0.isConnected }
            guard !connected || tunnels.first(where: { $0.name == name })
                .map({ acceptOverlaps(name, $0.overlaps(with: others)) }) ?? true else { return }
            setTunnel(name, connected: connected)
        case let .setOpen(name, isOpen): openTunnels = openTunnels.filter { $0 != name } + (isOpen ? [name] : [])
        case let .retry(name, peer): retry(name, [peer])
        case let .resetTraffic(name):
            guard let interface = tunnels.first(where: { $0.name == name })?.interface else { return }
            model.traffic[interface]?.reset()
        case .manageTunnels:
            manageMenu(tunnels, connectAtLaunch: connectAtLaunch)
                .popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        case let .edit(name, endpoint):
            guard let tunnel = tunnels.first(where: { $0.name == name }) else { return }
            closePanel { edit(tunnel, selecting: endpoint) }
        case .importConfigurations: closePanel(importConfigurations)
        case .installInstructions: closePanel(showInstallInstructions)
        case .checkForUpdates: closePanel(checkForUpdates)
        case .settings: closePanel(showSettings)
        case .about: closePanel(showAbout)
        case .quit: NSApp.terminate(nil)
        }
    }

    // MARK: Actions

    // tunnel related actions have the name of the tunnel as represented object
    func tunnel(for sender: NSMenuItem) -> Tunnel? {
        return tunnels.first { $0.name == sender.representedObject as? String }
    }

    @objc func toggleConnectAtLaunch(_ sender: NSMenuItem) {
        guard let name = tunnel(for: sender)?.name else { return }
        connectAtLaunch = connectAtLaunch.contains(name) ? connectAtLaunch.filter { $0 != name }
            : connectAtLaunch + [name]
    }

    private func showInstallInstructions() {
        showAlert("WireGuard tools not found", "Install these using Homebrew and open Peerlight again:\n\n"
            + "brew install wireguard-tools")
    }

    private func showSettings() {
        NSApp.activate(ignoringOtherApps: true)
        // create it again, as the login item might have been changed in System Settings
        settings?.close()
        settings = settingsWindow()
        settings?.makeKeyAndOrderFront(nil)
    }

    func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        let link = "github.com/b-mx/peerlight"
        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(string: link, attributes: [
                .link: "https://" + link,
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                .paragraphStyle: centered,
            ]),
            // the build number is the same as the version, don't show it twice
            .version: "",
        ])
    }
}
