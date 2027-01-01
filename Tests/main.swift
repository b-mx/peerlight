// Unit tests. These use a minimal test runner, as the frameworks for testing are only included with Xcode.

import Cocoa

var failures = 0

func expect(_ condition: Bool, _ message: String = "expectation failed", line: UInt = #line) {
    if condition { return }
    failures += 1
    print("  line \(line): \(message)")
}

func expectEqual<T: Equatable>(_ actual: T, _ expected: T, line: UInt = #line) {
    expect(actual == expected, "\(actual) is not equal to \(expected)", line: line)
}

func test(_ name: String, _ body: () throws -> Void) {
    let previousFailures = failures
    do {
        try body()
    } catch {
        failures += 1
        print("  \(error)")
    }
    print("\(failures == previousFailures ? "✓" : "✗") \(name)")
}

// provides a directory that is removed afterwards, its name contains characters that need quoting
func withTemporaryDirectory(_ body: (String) throws -> Void) throws {
    let path = NSTemporaryDirectory() + "it's \"\(UUID().uuidString)\""
    try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: path) }
    try body(path)
}

_ = NSApplication.shared

// base64 of "peerlight-test-key-not-a-secret!"
let testKey = "cGVlcmxpZ2h0LXRlc3Qta2V5LW5vdC1hLXNlY3JldCE=" // gitleaks:allow
let testConfiguration = """
# Configuration for testing
[Interface]
Address = 192.0.2.2/32, 2001:db8::2/128
  PrivateKey = \(testKey)
PostUp = echo it's "up" --password=secret
[peer]
publickey = \(testKey)
PresharedKey = \(testKey)
endpoint = 192.0.2.1:51820 # office
allowedips = 198.51.100.0/24
[Peer]
PublicKey = \(testKey)
AllowedIPs = 203.0.113.0/24
AllowedIPs = 2001:db8:1::/48
"""

// MARK: Tunnels and menu

let connectedTunnel = Tunnel(name: "office", interface: "utun1", configuration: testConfiguration)

test("Tunnel configuration") {
    expectEqual(connectedTunnel.addresses, ["192.0.2.2/32", "2001:db8::2/128"])
    expectEqual(connectedTunnel.peers, [
        Peer(endpoint: "192.0.2.1:51820", allowedIPs: ["198.51.100.0/24"], hasPresharedKey: true),
        Peer(endpoint: nil, allowedIPs: ["203.0.113.0/24", "2001:db8:1::/48"]),
    ])
    expectEqual(Tunnel(name: "a", configuration: "nonsense\n=\nEndpoint = a:1").peers, [])
}

test("Tunnel names") {
    expect(isValidTunnelName("wg0_home"))
    for name in ["", "a/b", "a b", "$(id)", "wg0\n", "sixteencharacter"] {
        expect(!isValidTunnelName(name), name)
    }
}

test("Wi-Fi") {
    let home = WiFiNetwork(name: "Home", hasPassword: true), cafe = WiFiNetwork(name: "Cafe", hasPassword: false)
    let rules: [TunnelName: WiFiPlace] = ["lab1": .trusted, "lab2": .trusted, "travel": .other]
    var switcher = WiFiSwitcher(place: nil), connected: Set<TunnelName> = ["manual"]
    // applies the changes, returns the tunnels that are connected after that
    func move(_ network: WiFiNetwork?, trusted: [String] = ["Home"]) -> [TunnelName] {
        let (off, on) = switcher.update(network, trusted: trusted, rules: rules, connected: connected)
        connected = connected.subtracting(off).union(on)
        return connected.sorted()
    }
    expectEqual(move(home), ["lab1", "lab2", "manual"])
    // sleep, a cable, or a name that isn't known
    expectEqual(move(nil), ["lab1", "lab2", "manual"])
    expectEqual(move(cafe), ["manual", "travel"])
    // turned off by the user, other changes of the same network don't turn it on again
    connected = ["lab1"]
    expectEqual(move(cafe), ["lab1"])
    expectEqual(move(nil), ["lab1"])
    expectEqual(move(cafe), ["lab1"])
    // the next network does, and leaves the lab that was turned on by the user alone
    expectEqual(move(WiFiNetwork(name: "Hotel", hasPassword: true)), ["lab1", "travel"])
    expectEqual(move(home), ["lab1", "lab2"])
    // a copy without a password isn't trusted, and trusting can be undone
    expectEqual(move(WiFiNetwork(name: "Home", hasPassword: false)), ["travel"])
    expectEqual(move(home), ["lab1", "lab2"])
    expectEqual(move(home, trusted: []), ["travel"])

    // after opening Peerlight elsewhere, with a tunnel that was left on
    switcher = WiFiSwitcher(place: .trusted)
    connected = ["lab1"]
    expectEqual(move(cafe), ["travel"])

    expectEqual(wiFiDescription(.trusted, home, trusted: ["Home"]), "Turns on with trusted Wi-Fi, like “Home”")
    expectEqual(wiFiDescription(.other, home, trusted: ["Home"]), "Turns on with other Wi-Fi")

    // the choices match the rules
    expectEqual(TurnOn.allCases.map { $0.place }, [nil, nil, .trusted, .other])
}

test("Standard shortcuts") {
    let actions = mainMenu().items.compactMap { $0.submenu }.flatMap { $0.items }.map { "\($0.keyEquivalent) \($0.action!)" }
    expect(actions.contains("v paste:"))
    expect(actions.contains("z undo:"))
}

// MARK: Traffic

test("Traffic rates") {
    var traffic = InterfaceTraffic()
    traffic.update(with: ["utun1": TrafficCounters(rx: 1000, tx: 100)], at: 10)
    expectEqual(traffic["utun1"]?.history, [])

    // rates are per second, not per sample
    traffic.update(with: ["utun1": TrafficCounters(rx: 5000, tx: 300)], at: 12)
    expectEqual(traffic["utun1"]?.rate, TrafficRate(rx: 2000, tx: 100))
    expectEqual(traffic["utun1"]?.total, TrafficCounters(rx: 5000, tx: 300))

    // a reset only affects the totals, and the next sample continues from there
    traffic["utun1"]?.reset()
    expectEqual(traffic["utun1"]?.total, TrafficCounters(rx: 0, tx: 0))
    expectEqual(traffic["utun1"]?.rate, TrafficRate(rx: 2000, tx: 100))
    traffic.update(with: ["utun1": TrafficCounters(rx: 5500, tx: 310)], at: 12.5)
    expectEqual(traffic["utun1"]?.total, TrafficCounters(rx: 500, tx: 10))
    expectEqual(traffic["utun1"]?.rate, TrafficRate(rx: 1000, tx: 20))

    // reconnecting resets the counters, this should not underflow
    traffic.update(with: ["utun1": TrafficCounters(rx: 10, tx: 10)], at: 13)
    expectEqual(traffic["utun1"]?.history, [])
    expectEqual(traffic["utun1"]?.total, TrafficCounters(rx: 10, tx: 10))

    for second in 1 ... 100 {
        traffic.update(with: ["utun1": TrafficCounters(rx: 10, tx: 10)], at: 13 + Double(second))
    }
    expectEqual(traffic["utun1"]?.history.count, trafficHistoryLength)

    // disconnected interfaces are forgotten
    traffic.update(with: [:], at: 200)
    expect(traffic.isEmpty)
}

test("Traffic counters") {
    let counters = readTrafficCounters(interfaces: ["lo0", "nonexistent0"])
    expect(counters["lo0"] != nil)
    expect(counters["nonexistent0"] == nil)
}

// MARK: Health

test("Peer health") {
    var tunnel = TunnelHealth()
    let start = Date(timeIntervalSince1970: 1_000_000)
    // seconds after start, handshake as seconds after start, bytes sent
    func update(_ seconds: Double, handshake: Double?, sent: Double) -> PeerState? {
        tunnel.update(["a": [handshake.map { 1_000_000 + $0 } ?? 0, sent]], now: start + seconds, time: seconds)
        return tunnel.peers["a"]?.state
    }
    func summary(_ seconds: Double) -> String? { return tunnel.peers["a"]?.summary(now: start + seconds) }

    expectEqual(update(0, handshake: nil, sent: 0), .idle)
    expectEqual(summary(0), "Idle")
    expectEqual(update(5, handshake: 4, sent: 100), .responding)
    expectEqual(summary(34), "30 s ago")

    // an old handshake is fine as long as nothing is sent
    expectEqual(update(1000, handshake: 4, sent: 100), .idle)
    expectEqual(update(2000, handshake: 4, sent: 100), .idle)
    // sending without response
    expectEqual(update(2005, handshake: 4, sent: 248), .waiting)
    expectEqual(update(2030, handshake: 4, sent: 400), .waiting)
    expectEqual(update(2035, handshake: 4, sent: 800), .failing)
    expectEqual(summary(2044), "No handshake for 34 min")
    // WireGuard stops trying after a while, that doesn't mean it is solved
    expectEqual(update(2300, handshake: 4, sent: 800), .failing)
    expectEqual(update(2305, handshake: 2304, sent: 900), .responding)

    // a server that never responded, already sending when the app starts
    tunnel = TunnelHealth()
    expectEqual(update(0, handshake: nil, sent: 148), .waiting)
    expectEqual(summary(0), "Waiting…")
    expectEqual(update(30, handshake: nil, sent: 148), .failing)
    expectEqual(summary(30), "No handshake yet")
}

test("Tunnel status") {
    let start = Date(timeIntervalSince1970: 1_000_000)
    let ok = [1_000_000, 5.0], failing = [0, 148.0], idle = [0, 0.0]
    func status(_ peers: [[Double]], seconds: Double = 30, requested: Bool? = nil) -> TunnelStatus {
        let ids = (0 ..< peers.count).map { "10.0.0.\($0)/32" }
        var health = TunnelHealth()
        for time in [0, seconds] {
            health.update(Dictionary(uniqueKeysWithValues: zip(ids, peers)), now: start + time, time: time)
        }
        let configuration = ids.map { "[Peer]\nAllowedIPs = \($0)" }.joined(separator: "\n")
        return TunnelStatus(Tunnel(name: "a", interface: "utun1", configuration: configuration),
                            requested: requested, health: health)
    }
    func check(_ status: TunnelStatus, _ state: TunnelState, _ summary: String, _ peerSummary: String) {
        expectEqual(status.state, state)
        expectEqual(status.summary(now: start + 30), summary)
        expectEqual(status.peerSummary, peerSummary)
    }
    check(status([ok]), .connected, "Connected, 1 peer", "Responding")
    check(status([ok, ok]), .connected, "Connected, 2 peers", "All 2 responding")
    // idle is not an issue
    check(status([ok, idle, idle]), .connected, "Connected, 3 peers", "3 peers, 2 idle")
    check(status([ok, ok, failing]), .attention, "1 of 3 peers not responding", "1 of 3 not responding")
    check(status([failing, failing]), .failed, "No handshake yet", "2 of 2 not responding")
    check(status([failing], seconds: 10), .connecting, "Connecting…", "1 peer")
    // the peer with the problem comes first
    expectEqual(status([ok, ok, failing]).peers.map { $0.peer.id }, ["10.0.0.2/32", "10.0.0.0/32", "10.0.0.1/32"])

    // the switch shows what was asked for, the state what is
    let off = Tunnel(name: "a")
    expectEqual(TunnelStatus(off).state, .off)
    expectEqual(TunnelStatus(off, requested: true).state, .connecting)
    expect(TunnelStatus(off, requested: true).isRequested)
    expectEqual(status([ok], requested: false).state, .connected)
    expect(!status([ok], requested: false).isRequested)

    expectEqual(statusIconName([TunnelStatus(off)]), "menubar-offTemplate")
    expectEqual(statusIconName([TunnelStatus(off), status([ok])]), "menubar-connectedTemplate")
    expectEqual(statusIconName([status([ok]), status([failing])]), "menubar-attentionTemplate")
    expectEqual(statusDescription([TunnelStatus(off)]), "Peerlight, off")
    expectEqual(statusDescription([status([ok, failing])]), "Peerlight, connected to a, 1 peer not responding")
}

test("Formatting") {
    expectEqual([0, 176, 5200, 7000, 67400, 999_700, 319_500_000, 5_280_000_000].map(formatBytes),
                ["0 B", "176 B", "5.2 KB", "7.0 KB", "67 KB", "1.0 MB", "319.5 MB", "5.28 GB"])
    expectEqual([-1, 59, 60, 3600, 90000].map(formatDuration), ["0 s", "59 s", "1 min", "1 h", "1 d"])
}

test("Address to request a handshake") {
    expectEqual(["10.20.0.1/32", "10.0.0.0/24", "0.0.0.0/0", "::/0", "fd00::1"].map(address),
                ["10.20.0.1", "10.0.0.0", "192.0.2.1", "2001:db8::1", "fd00::1"])
}

test("Updates") {
    expectEqual(Badge(hasIssue: false, hasUpdate: false), nil)
    expectEqual(Badge(hasIssue: false, hasUpdate: true), .update)
    expectEqual(Badge(hasIssue: true, hasUpdate: true), .issue)

    expect(isNewer("1.0.1", than: "1.0.0"))
    expect(isNewer("1.10.0", than: "1.9.9"))
    expect(isNewer("2.0.0", than: "1.10.10"))
    expect(!isNewer("1.0.0", than: "1.0.0"))
    expect(!isNewer("1.9.0", than: "1.10.0"))

    func version(_ json: String) -> String? { return releaseVersion(from: Data(json.utf8)) }
    expectEqual(version(#"{"tag_name": "v1.10.0", "draft": false}"#), "1.10.0")
    for tag in ["1.1.0", "v1.1", "v1.1.0-beta", "v1.1.0/../..", "v1.1.0\\n", "latest", ""] {
        expectEqual(version("{\"tag_name\": \"\(tag)\"}"), nil)
    }
    expectEqual(version(#"{"message": "Not Found"}"#), nil)
    expectEqual(version("<html>"), nil)

    let now = Date()
    expect(isUpdateCheckDue(last: nil, now: now))
    expect(!isUpdateCheckDue(last: now - 23 * 60 * 60, now: now))
    expect(isUpdateCheckDue(last: now - 24 * 60 * 60, now: now))
    expect(isUpdateCheckDue(last: now + 48 * 60 * 60, now: now))
}

test("Outages") {
    var outage = Outage(at: 100)
    // tries right away, but only reports what isn't solved by that
    expect(outage.shouldAttempt(at: 100))
    expect(!outage.shouldReport(at: 100))
    expect(!outage.shouldAttempt(at: 105))
    expect(!outage.shouldReport(at: 129))
    expect(outage.shouldReport(at: 130))
    expect(!outage.shouldReport(at: 135))
    expect(outage.shouldAttempt(at: 160))
    outage.remindLater()
    expect(outage.shouldReport(at: 4000))
    // less often after a while
    let attempts = stride(from: 165.0, to: 100 + 3 * 60 * 60, by: 5).filter { outage.shouldAttempt(at: $0) }
    expectEqual(Array(attempts.prefix(2)), [220, 280])
    expectEqual(attempts.suffix(2).reduce(0) { $1 - $0 }, 15 * 60)

    expectEqual(NotificationAction.tunnel(from: NotificationAction.identifier(for: "update")), "update")
    expectEqual(NotificationAction.tunnel(from: "update"), nil)

    var health = TunnelHealth()
    for time in [0.0, 30] {
        health.update(["10.0.0.1/32": [0, 148], "10.0.0.2/32": [0, 0]], now: Date(), time: time)
    }
    let tunnel = Tunnel(name: "office", interface: "utun1", configuration:
        "[Peer]\nEndpoint = vpn.example.com:1\nAllowedIPs = 10.0.0.1\n[Peer]\nAllowedIPs = 10.0.0.2")
    let (title, body) = outageDescription(TunnelStatus(tunnel, health: health))
    expectEqual(title, "office is partly down")
    expectEqual(body, "vpn.example.com:1 doesn't respond. Peerlight keeps trying.")
}

test("Network addresses") {
    for (text, expected) in [
        ("10.20.0.1", "10.20.0.1/32"), ("10.20.0.1/24", "10.20.0.0/24"), ("10.20.15.1/20", "10.20.0.0/20"),
        ("1.2.3.4/0", "0.0.0.0/0"), ("2001:DB8:0:0::1", "2001:db8::1/128"), ("fd00:1:2:3::1/48", "fd00:1:2::/48"),
        ("::/0", "::/0"), ("nonsense", "nonsense"), ("10.0.0.1/33", "10.0.0.1/33"),
    ] {
        expectEqual(networkAddress(text), expected)
    }
}

// MARK: Configuration

test("Overlapping tunnels") {
    func tunnel(_ name: String, _ networks: String...) -> Tunnel {
        return Tunnel(name: name, interface: "utun1",
                      configuration: networks.map { "[Peer]\nAllowedIPs = \($0)" }.joined(separator: "\n"))
    }
    func check(_ first: String, _ second: String, _ expected: [Overlap], line: UInt = #line) {
        expectEqual(tunnel("a", first).overlaps(with: [tunnel("a", first), tunnel("b", second)]), expected, line: line)
    }
    func same(_ network: String) -> Overlap { return Overlap(network: network, other: "b", isSame: true) }

    check("10.0.0.0/24", "10.0.1.0/24", [])
    // written differently, but the same network
    check("10.0.0.1/24", "10.0.0.99/24", [same("10.0.0.0/24")])
    check("10.0.0.1", "10.0.0.1/32", [same("10.0.0.1/32")])
    check("fd00:0::1/64", "fd00::/64", [same("fd00::/64")])
    // only the tunnel with the larger network loses traffic
    check("10.0.0.0/8", "10.1.0.0/24, 11.0.0.0/24", [Overlap(network: "10.1.0.0/24", other: "b", isSame: false)])
    check("10.1.0.0/24", "10.0.0.0/8", [])
    check("10.0.0.0/8, 10.1.0.0/24", "10.1.0.0/24", [same("10.1.0.0/24")])
    // everything, except for what is in another tunnel, is common and works
    check("0.0.0.0/0, ::/0", "10.0.0.0/8, fd00::/64", [])
    check("0.0.0.0/0, ::/0", "0.0.0.0/1, 128.0.0.0/1", [same("0.0.0.0/1")])
    // IPv4 is not within IPv6, and nonsense is ignored
    check("::/8", "0.0.0.0/16, nonsense, 10.0.0.0/99", [])

    // nothing is routed with "Table = off"
    let unrouted = Tunnel(name: "c", interface: "utun1", configuration:
        "[Interface]\nTable = off\n[Peer]\nAllowedIPs = 10.0.0.0/24")
    expectEqual(unrouted.overlaps(with: [tunnel("a", "10.0.0.0/24")]), [])
    expectEqual(tunnel("a", "10.0.0.0/24").overlaps(with: [unrouted]), [])

    let overlaps = tunnel("a", "0.0.0.0/0", "::/0", "10.0.0.0/24", "10.0.1.0/24")
        .overlaps(with: [tunnel("c", "10.0.0.0/24"), tunnel("b", "0.0.0.0/0", "::/0", "10.0.0.0/24", "10.0.1.0/24")])
    expectEqual(overlapSummary(overlaps), ["b: all IPv4 traffic, 10.0.0.0/24, 10.0.1.0/24 and 1 more", "c: 10.0.0.0/24"])
}

test("Valid configuration") {
    expectEqual(ConfigurationSyntax(testConfiguration).issues.count, 0)
    let config = """
    # comment = [ignored]
      [interface]
    PRIVATEKEY=\(testKey) # trailing
    Address = 10.0.0.1/24, fd00::1/64
    Address = 10.0.0.2
    DNS = 1.1.1.1, example.com
    FwMark = 0xca6c
    MTU = 1420
    Table = off
    PostUp = echo "it's" # not a comment
    [Peer]
    PublicKey = \(testKey)
    AllowedIPs =
    Endpoint = [2001:db8::1]:51820
    PersistentKeepalive = off
    [Peer]
    PublicKey = \(testKey)
    AllowedIPs = 0.0.0.0/0,::/0
    Endpoint = vpn.example.com:51820
    """
    for text in [config, config.replacingOccurrences(of: "\n", with: "\r\n")] {
        let syntax = ConfigurationSyntax(text)
        expectEqual(syntax.issues.map { "\($0.line) \($0.message)" }, [])
        expectEqual(syntax.commands, ["PostUp = echo \"it's\" # not a comment"])
    }
}

test("Invalid configuration") {
    let interface = "[Interface]\nPrivateKey = \(testKey)\n"
    let peer = interface + "[Peer]\nPublicKey = \(testKey)\n"
    // every line that is added should cause exactly one error on that line
    for line in ["Address = 10.0.0.300/24", "Address = 10.0.0.1/33", "Address = 10.0.0.1,", "MTU = big",
                 "ListenPort = 65536", "SaveConfig = yes", "FwMark = 0x", "Endpoint = 192.0.2.1:1", "Foo = bar",
                 "Address", "= 1", "; comment", "PrivateKey = abc=", "DNS =", "PostUp ="]
    {
        let errors = ConfigurationSyntax(interface + line).errors
        expectEqual(errors.map { $0.line }, [3])
    }
    for line in ["Endpoint = 192.0.2.1", "Endpoint = 2001:db8::1:51820", "Endpoint = host:0", "Endpoint = :1",
                 "AllowedIPs = 10.0.0.0/8 10.1.0.0/16", "AllowedIPs = ::/129", "PersistentKeepalive = -1",
                 "Address = 10.0.0.1", "[Interface]", "[Pear]"]
    {
        expectEqual(ConfigurationSyntax(peer + line).errors.map { $0.line }, [5])
    }
    expectEqual(ConfigurationSyntax("").errors.count, 1)
    expectEqual(ConfigurationSyntax(interface + "[Peer]").errors.map { $0.line }, [3])
    // a private key might also be set using PostUp
    expectEqual(ConfigurationSyntax("[Interface]").errors.count, 0)
    expectEqual(ConfigurationSyntax("[Interface]").issues.count, 1)
    // changes to a connected tunnel are lost when it saves its configuration
    expectEqual(ConfigurationSyntax(interface + "SaveConfig = true", connected: true).issues.count, 1)
    expectEqual(ConfigurationSyntax(interface + "SaveConfig = true").issues.count, 0)
}

test("Highlighting") {
    // offsets should be right in presence of characters outside of the basic plane
    let text = "# 🐉\n[Interface]\nMTU = 1 # x" as NSString
    let tokens = ConfigurationSyntax(text as String).tokens.map { "\($0.kind) \(text.substring(with: $0.range))" }
    expectEqual(tokens, ["comment # 🐉", "section [Interface]", "comment # x", "key MTU", "value 1"])
}

test("Editor") {
    let config = "[Interface]\nPrivateKey = \(testKey)\n"
    let (_, textView) = configurationEditor(name: "wg0", text: config, connected: false)
    var issues = -1
    textView.onSyntaxChange = { issues = $0.issues.count }
    // validation is live
    textView.insertText("Foo = bar\n", replacementRange: NSRange(location: 0, length: 0))
    expectEqual(issues, 1)
    textView.selectAll(nil)
    textView.insertText(config, replacementRange: textView.selectedRange())
    expectEqual(issues, 0)
    expectEqual(textView.string, config)
}

test("Configuration scripts") {
    try withTemporaryDirectory { directory in
        let configurations = directory + "/etc"
        let file = configurations + "/wg0.conf"
        // run a script like the app would, but without privileges
        func run(_ action: ConfigurationAction) -> String? {
            let script = configurationScript(action, name: "wg0", directories: ["/nonexistent", configurations])
            let source = appleScript(running: script, prompt: "\"test\"")
                .replacingOccurrences(of: "with administrator privileges ", with: "")
            var error: NSDictionary?
            let result = NSAppleScript(source: source)!.executeAndReturnError(&error)
            return error == nil ? result.stringValue ?? "" : nil
        }
        func permissions() throws -> Int? {
            return try FileManager.default.attributesOfItem(atPath: file)[.posixPermissions] as? Int
        }

        expectEqual(run(.read), nil)
        try withTemporaryFiles([testConfiguration]) {
            expect(run(.create(from: $0[0])) != nil)
            // existing configurations are not overwritten by an import
            expectEqual(run(.create(from: $0[0])), nil)
        }
        expectEqual(try permissions(), 0o600)
        expectEqual(run(.read), testConfiguration)

        // contents and permissions survive editing
        try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: file)
        let edited = testConfiguration + "\n# \\ \"quotes\" 'é' $HOME\n\n"
        try withTemporaryFiles([edited]) { expect(run(.replace(from: $0[0])) != nil) }
        expectEqual(run(.read), edited)
        expectEqual(try permissions(), 0o640)

        // a failed edit leaves the existing configuration untouched
        expectEqual(run(.replace(from: "/nonexistent/file")), nil)
        expectEqual(run(.read), edited)

        expect(run(.delete) != nil)
        // no temporary files are left behind
        expectEqual(try FileManager.default.contentsOfDirectory(atPath: configurations), [])
    }
}

test("Suggested tunnel names") {
    expectEqual(suggestedTunnelName("example-laptop_development"), "example-laptop_")
    expectEqual(suggestedTunnelName("my tunnel é"), "my-tunnel--")
    expect(isValidTunnelName(suggestedTunnelName("too long for a tunnel\n")))
}

test("Import") {
    func shell(_ command: String, in directory: String) throws -> String {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        process.currentDirectoryURL = URL(fileURLWithPath: directory)
        process.standardOutput = output
        try process.run()
        defer { process.waitUntilExit() }
        return String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }
    expectEqual(zipPattern("-a[1]*?\\.conf"), "[-]a[[]1][*][?]\\\\.conf")

    try withTemporaryDirectory { directory in
        _ = try shell(#"""
        mkdir -p 'my [1]*' etc __MACOSX
        printf 'home\r\n' > home.conf; printf office > 'my [1]*/office.conf'; printf dash > ./-x.conf
        printf bad > 'too long for a tunnel.conf'; printf no > readme.txt; printf hidden > __MACOSX/._home.conf
        head -c 1500000 /dev/zero > big.conf
        zip -qr all.zip . ; zip -q empty.zip readme.txt; printf nonsense > broken.zip
        """#, in: directory)
        func files(_ name: String) -> (files: [String], problems: Int) {
            var problems: [String] = []
            let files = configurationFiles(in: URL(fileURLWithPath: directory + "/" + name), &problems)
            return (files.map { "\($0.name)=\($0.contents)" }.sorted(), problems.count)
        }
        expectEqual(files("all.zip").files, ["-x=dash", "home=home\n", "office=office", "too long for a tunnel=bad"])
        expectEqual(files("all.zip").problems, 1)
        expectEqual(files("home.conf").files, ["home=home\n"])
        for name in ["empty.zip", "broken.zip", "missing.zip", "big.conf", "missing.conf"] {
            expectEqual(files(name).files, [])
            expectEqual(files(name).problems, 1)
        }

        // the second one exists already, this doesn't stop the third
        try withTemporaryFiles(["one", "two", "three"]) {
            let output = try shell(importScript(Array(zip(["a", "a", "c"], $0)), directories: [directory + "/etc"]),
                                   in: directory)
            expectEqual(output, "a: A configuration with this name already exists.\n")
        }
        expectEqual(try shell("cat etc/a.conf etc/c.conf; ls -A etc | wc -l | tr -d ' '", in: directory), "onethree2\n")
    }
}

// MARK: Helper

test("Only public configuration leaves the helper") {
    let text = WireGuard.publicConfiguration(testConfiguration)
    expect(!text.contains(testKey))
    expect(!text.contains("secret"))
    let tunnel = Tunnel(name: "office", interface: "utun1", configuration: text)
    expectEqual(tunnel.peers, connectedTunnel.peers)
    expectEqual(tunnel.addresses, connectedTunnel.addresses)
    // none of these is a key
    for line in ["PresharedKey =", "PresharedKey = # later", "# PresharedKey = \(testKey)",
                 "PresharedKey = " + String(repeating: "A", count: 43) + "="] {
        expect(!WireGuard.publicConfiguration("[Peer]\n" + line).contains("Preshared"), line)
    }
}

test("Preshared keys") {
    let with = Peer(endpoint: "192.0.2.1:51820", hasPresharedKey: true), without = Peer(endpoint: "192.0.2.2:51820")
    expectEqual(presharedKeySummary([]), [])
    expectEqual(presharedKeySummary([without, without]), ["None"])
    expectEqual(presharedKeySummary([with]), ["Set"])
    expectEqual(presharedKeySummary([with, with]), ["Set for all peers"])

    // what the running tunnel uses wins over the configuration, unless it isn't known or the tunnel is off
    func hasKey(configured: Bool, running: [Double], interface: TunnelInterface? = "utun1") -> Bool {
        var health = TunnelHealth()
        health.update(["10.0.0.1/32": [0, 0] + running], now: Date(), time: 0)
        let tunnel = Tunnel(name: "a", interface: interface, configuration: "[Peer]\nAllowedIPs = 10.0.0.1/32\n"
            + (configured ? "PresharedKey = hidden" : ""))
        let status = TunnelStatus(tunnel, health: health)
        expectEqual(status.peers[0].peer.hasPresharedKey, status.tunnel.peers[0].hasPresharedKey)
        return status.tunnel.peers[0].hasPresharedKey
    }
    expect(hasKey(configured: false, running: [1]))
    expect(!hasKey(configured: true, running: [0]))
    expect(hasKey(configured: true, running: []))
    expect(hasKey(configured: true, running: [0], interface: nil))
    expectEqual(presharedKeySummary([with, without, Peer(allowedIPs: ["10.0.0.0/8"])]),
                ["Missing for 192.0.2.2:51820", "Missing for 10.0.0.0/8"])
}

test("Peer status") {
    let dump = "utun4\t\(testKey)\tpublic\t51820\toff\n"
        + "utun4\tpublic\t\(testKey)\t192.0.2.1:51820\t10.0.0.0/8,::/0\t1700000000\t12\t345\t25\n"
        + "utun4\tother\t(none)\t(none)\t192.0.2.0/24\t0\t0\t0\toff\n"
    let expected = ["utun4": ["10.0.0.0/8,::/0": [1_700_000_000.0, 345, 1], "192.0.2.0/24": [0, 0, 0]]]
    expectEqual(WireGuard.peerStatus(fromDump: dump), expected)
    expectEqual(WireGuard.peerStatus(fromDump: "Unable to access interface\n"), [:])
}

test("Refresh endpoints") {
    try withTemporaryDirectory { directory in
        for path in ["/bin", "/etc/wireguard", "/run"] {
            try FileManager.default.createDirectory(atPath: directory + path, withIntermediateDirectories: true)
        }
        let line = { (key: String, handshake: Int) in "\(key)\t(none)\told:1\t10.0.0.0/8\t\(handshake)\t0\t0\toff" }
        try (["private\tpublic\t1\toff", line("stale=", 1000), line("working=", 9900), line("never=", 0),
              line("roaming=", 0), line("unknown=", 0)].joined(separator: "\n") + "\n")
            .write(toFile: directory + "/dump", atomically: true, encoding: .utf8)
        try "#!/bin/sh\ncd \"${0%/*}/..\"\n[ $1 = show ] && exec cat dump\necho \"$@\" >> log\n"
            .write(toFile: directory + "/bin/wg", atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory + "/bin/wg")
        try "utun9\n".write(toFile: directory + "/run/wg0.name", atomically: true, encoding: .utf8)
        try ("[Interface]\nPrivateKey = secret=\n[Peer]\nPublicKey = stale=\nEndpoint = a.example.com:1 # x\n"
            + "[Peer]\nendpoint=b.example.com:2\npublickey=working=\n[peer]\nPublicKey = never=\r\n"
            + "Endpoint = $(touch x);[2001:db8::1]:3\n[Peer]\nPublicKey = roaming=")
            .write(toFile: directory + "/etc/wireguard/wg0.conf", atomically: true, encoding: .utf8)

        let wireGuard = WireGuard(tools: directory, configurationDirectory: directory + "/etc/wireguard",
                                  runDirectory: directory + "/run", owner: getuid())
        for name in ["../wg0", "wg1", "wg0"] { wireGuard.refreshEndpoints(of: name, now: Date(timeIntervalSince1970: 10000)) }
        // only peers without a recent handshake, and the configuration is never run as command
        expectEqual(try String(contentsOfFile: directory + "/log", encoding: .utf8),
                    "set utun9 peer stale= endpoint a.example.com:1\n"
                        + "set utun9 peer never= endpoint $(touch x);[2001:db8::1]:3\n")
        expect(!FileManager.default.fileExists(atPath: directory + "/x"))
    }
}

test("Helper over XPC") {
    try withTemporaryDirectory { directory in
        let files = FileManager.default
        for path in ["/bin", "/etc/wireguard", "/run"] {
            try files.createDirectory(atPath: directory + path, withIntermediateDirectories: true)
        }
        // stand-ins, also for bash as that runs wg-quick
        try files.createSymbolicLink(atPath: directory + "/bin/bash", withDestinationPath: "/bin/bash")
        try "echo \"$1 ${2##*/}\"\n[ $1 = up ]".write(toFile: directory + "/bin/wg-quick", atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory + "/bin/wg-quick")
        try "#!/bin/sh\necho 'utun9\tkey\t(none)\thost:1\t0.0.0.0/0\t17\t0\t148\toff'"
            .write(toFile: directory + "/bin/wg", atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory + "/bin/wg")
        try testConfiguration.write(toFile: directory + "/etc/wireguard/wg0.conf", atomically: true, encoding: .utf8)
        try "utun9\n".write(toFile: directory + "/run/wg0.name", atomically: true, encoding: .utf8)

        let helper = Helper(wireGuard: WireGuard(
            tools: directory, configurationDirectory: directory + "/etc/wireguard",
            runDirectory: directory + "/run", owner: getuid()
        ))
        let listener = NSXPCListener.anonymous()
        listener.delegate = helper
        listener.resume()
        let connection = NSXPCConnection(listenerEndpoint: listener.endpoint)
        connection.remoteObjectInterface = NSXPCInterface(with: HelperProtocol.self)
        connection.resume()

        let done = DispatchSemaphore(value: 0)
        let proxy = connection.remoteObjectProxyWithErrorHandler { expect(false, "\($0)") } as! HelperProtocol
        proxy.getState { tunnels, directories, installed in
            expectEqual(tunnels["wg0"]?.first, "utun9")
            expectEqual(directories.last, directory + "/etc/wireguard")
            expect(installed)
            done.signal()
        }
        proxy.setTunnel("wg0", connected: true) { expectEqual($0, nil); done.signal() }
        proxy.setTunnel("wg0", connected: false) { expectEqual($0, "down wg0.conf\n"); done.signal() }
        proxy.setTunnel("../wg0", connected: true) { expectEqual($0, "Invalid tunnel name."); done.signal() }
        proxy.getPeerStatus { expectEqual($0, ["utun9": ["0.0.0.0/0": [17, 148, 0]]]); done.signal() }
        proxy.refreshEndpoints(of: "wg0") { done.signal() }
        for _ in 1 ... 6 { expect(done.wait(timeout: .now() + 5) == .success, "no reply") }
    }
}

test("Protected configurations") {
    try withTemporaryDirectory { directory in
        let files = FileManager.default, configurations = directory + "/etc/wireguard"
        try files.createDirectory(atPath: configurations, withIntermediateDirectories: true)
        for name in ["safe", "writable"] {
            try testConfiguration.write(toFile: "\(configurations)/\(name).conf", atomically: true, encoding: .utf8)
        }
        try files.setAttributes([.posixPermissions: 0o666], ofItemAtPath: configurations + "/writable.conf")
        try files.createSymbolicLink(atPath: configurations + "/link.conf", withDestinationPath: "safe.conf")
        let wireGuard = WireGuard(tools: directory, configurationDirectory: configurations, owner: getuid())
        expectEqual(wireGuard.tunnelNames(), ["safe"])
        // files of a user are never used by the real helper
        let real = WireGuard(tools: directory, configurationDirectory: configurations)
        expectEqual(real.tunnelNames(), getuid() == 0 ? ["safe"] : [])

        // a directory above it that others can change makes it unsafe as well
        try files.setAttributes([.posixPermissions: 0o777], ofItemAtPath: directory + "/etc")
        expectEqual(wireGuard.tunnelNames(), [])
    }
}

test("Allowed users") {
    expect(isAllowed(0))
    // nobody, and one that doesn't exist
    expect(!isAllowed(uid_t(bitPattern: -2)))
    expect(!isAllowed(54321))
}

func runShell(_ script: String) throws -> (status: Int32, output: String) {
    let process = Process(), output = Pipe()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = ["-c", script]
    process.standardOutput = output
    process.standardError = output
    try process.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, String(decoding: data, as: UTF8.self))
}

// the same script the app runs as root, but in a temporary directory
test("Setup script") {
    guard let prefix = SetupLocations().prefixes.first(where: {
        FileManager.default.isExecutableFile(atPath: $0 + "/bin/wg-quick")
    }) else { return print("  skipped, as the WireGuard tools are not installed") }
    try withTemporaryDirectory { directory in
        let files = FileManager.default, source = directory + "/prefix"
        try files.createDirectory(atPath: source + "/etc/wireguard", withIntermediateDirectories: true)
        try files.createDirectory(atPath: source + "/bin", withIntermediateDirectories: true)
        for tool in ["wg", "wg-quick", "wireguard-go", "bash"] {
            try files.copyItem(atPath: URL(fileURLWithPath: "\(prefix)/bin/\(tool)").resolvingSymlinksInPath().path,
                               toPath: "\(source)/bin/\(tool)")
        }
        for name in ["home", "office"] {
            try name.write(toFile: "\(source)/etc/wireguard/\(name).conf", atomically: true, encoding: .utf8)
        }
        // the link that some guides for Homebrew recommend
        try files.createSymbolicLink(atPath: directory + "/wireguard", withDestinationPath: source + "/etc/wireguard")

        let locations = SetupLocations(tools: directory + "/tools", configurations: directory + "/wireguard",
                                       prefixes: [directory + "/missing", source], owner: NSUserName())
        expect(locations.hasOutdatedTools)
        let result = try runShell(setupScript(locations))
        expect(result.status == 0, result.output)
        expect(!locations.hasOutdatedTools)

        // the copies work, and use nothing that belongs to the user
        let bash = shellQuoted(locations.tools + "/bin/bash")
        let loaded = try runShell("DYLD_PRINT_LIBRARIES=1 \(bash) -c 'echo version ${BASH_VERSINFO[0]}'")
        expect(loaded.status == 0 && loaded.output.contains("version "), loaded.output)
        expect(loaded.output.contains("/tools/lib/"), loaded.output)
        expect(!loaded.output.contains(prefix + "/"), loaded.output)
        expectEqual(try runShell("\(shellQuoted(locations.tools + "/bin/wg")) --version").status, 0)
        expectEqual(try runShell("find \(shellQuoted(locations.tools)) -perm +022").output, "")
        expectEqual(try files.contentsOfDirectory(atPath: locations.tools).sorted(), ["bin", "lib", "sources"])

        // configurations moved, and the link is a directory now
        expectEqual(try files.contentsOfDirectory(atPath: source + "/etc/wireguard"), [])
        expectEqual(try files.contentsOfDirectory(atPath: locations.configurations).sorted(), ["home.conf", "office.conf"])
        expect((try? files.destinationOfSymbolicLink(atPath: locations.configurations)) == nil)
        let wireGuard = WireGuard(tools: locations.tools, configurationDirectory: locations.configurations, owner: getuid())
        expectEqual(wireGuard.tunnelNames(), ["home", "office"])

        // running it again doesn't overwrite a tunnel, and repairs permissions
        try "other".write(toFile: source + "/etc/wireguard/home.conf", atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o666], ofItemAtPath: locations.configurations + "/office.conf")
        expectEqual(locations.unprotectedTunnels(besides: ["home"]), ["office"])
        try "changed".write(toFile: source + "/bin/wg", atomically: true, encoding: .utf8)
        expect(locations.hasOutdatedTools)
        // not something that runs, so the previous copies should stay
        expect(try runShell(setupScript(locations)).status != 0)
        expectEqual(try runShell("\(shellQuoted(locations.tools + "/bin/wg")) --version").status, 0)
        try "#!/bin/sh".write(toFile: source + "/bin/wg", atomically: true, encoding: .utf8)
        expectEqual(try runShell(setupScript(locations)).status, 0)
        expectEqual(try String(contentsOfFile: locations.configurations + "/home.conf", encoding: .utf8), "home")
        expectEqual(wireGuard.tunnelNames(), ["home", "office"])
    }
}

test("Helper install script") {
    // only check the syntax, as installing requires root
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = ["-n", "-c", setupScript() + helperInstallScript(source: "/Applications/it's.app/helper")]
    try process.run()
    process.waitUntilExit()
    expectEqual(process.terminationStatus, 0)
}

print(failures == 0 ? "All tests passed" : "\(failures) failures")
exit(failures == 0 ? 0 : 1)
