// Turn tunnels on and off depending on the Wi-Fi network

import Cocoa
import CoreLocation
import CoreWLAN

enum WiFiPlace: String {
    case trusted, other

    var name: String { return self == .trusted ? "trusted Wi-Fi" : "other Wi-Fi" }
}

struct WiFiNetwork: Equatable {
    let name: String
    // Anyone can use the name of a trusted network. With a password that doesn't work, as a Mac doesn't connect to a
    // network that doesn't know it.
    let hasPassword: Bool

    func place(trusted: [String]) -> WiFiPlace {
        return hasPassword && trusted.contains(name) ? .trusted : .other
    }
}

// Remembers the network, so tunnels only change when that does. What the user turns on or off in the meantime stays
// that way.
struct WiFiSwitcher {
    private var network: WiFiNetwork?
    // where the Mac was before, also before Peerlight was opened
    private(set) var place: WiFiPlace?

    init(place: WiFiPlace?) { self.place = place }

    // rules: where each tunnel should be on. Nothing changes without Wi-Fi, or when its name isn't known.
    mutating func update(_ network: WiFiNetwork?, trusted: [String], rules: [TunnelName: WiFiPlace],
                         connected: Set<TunnelName>) -> (off: [TunnelName], on: [TunnelName])
    {
        guard let network = network else { return ([], []) }
        let place = network.place(trusted: trusted), previous = self.place
        guard network != self.network || place != previous else { return ([], []) }
        self.network = network
        self.place = place
        return (
            // only from the place that was left, others were turned on by the user
            off: rules.filter { $0.value == previous && $0.value != place && connected.contains($0.key) }.keys.sorted(),
            on: rules.filter { $0.value == place && !connected.contains($0.key) }.keys.sorted()
        )
    }
}

// Shown in the details of a tunnel, so it is clear why it is on
func wiFiDescription(_ rule: WiFiPlace, _ network: WiFiNetwork?, trusted: [String]) -> String {
    guard let network = network, network.place(trusted: trusted) == rule else { return "Turns on with \(rule.name)" }
    return "Turns on with \(rule.name), like “\(network.name)”"
}

// The current network. macOS only tells its name to apps that can use the location.
class WiFi: NSObject, CLLocationManagerDelegate {
    var onAuthorizationChanged: () -> Void = {}
    private let location = CLLocationManager()

    override init() {
        super.init()
        location.delegate = self
    }

    var isAuthorized: Bool { return location.authorizationStatus == .authorizedAlways }

    var network: WiFiNetwork? {
        guard isAuthorized, let interface = CWWiFiClient.shared().interface(), let name = interface.ssid() else { return nil }
        // not WEP, as that is easy to break
        let protected: [CWSecurity] = [
            .wpaPersonal, .wpaPersonalMixed, .wpa2Personal, .personal, .wpaEnterprise, .wpaEnterpriseMixed,
            .wpa2Enterprise, .enterprise, .wpa3Personal, .wpa3Enterprise, .wpa3Transition,
        ]
        return WiFiNetwork(name: name, hasPassword: protected.contains(interface.security()))
    }

    // macOS only asks once, after that it can only be changed in System Settings
    func authorize() {
        guard !isAuthorized else { return }
        NSApp.activate(ignoringOtherApps: true)
        if location.authorizationStatus == .notDetermined { return location.requestWhenInUseAuthorization() }
        if showAlert("Peerlight can't see which Wi-Fi you use", "Tunnels don't change with the Wi-Fi until you allow "
            + "Peerlight in System Settings > Privacy & Security > Location Services. macOS needs this for the name of "
            + "the network, Peerlight doesn't use your location.", buttons: ["Open System Settings", "Cancel"]) == 0
        {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!)
        }
    }

    func locationManagerDidChangeAuthorization(_: CLLocationManager) { onAuthorizationChanged() }
}
