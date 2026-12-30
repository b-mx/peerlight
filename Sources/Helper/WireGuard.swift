// Interface with wg and wg-quick

import Foundation

struct WireGuard {
    // Homebrew on Apple Silicon, Homebrew on Intel, MacPorts
    static let defaultPrefixes = ["/opt/homebrew", "/usr/local", "/opt/local"]

    let prefix: String
    let wgQuickPath: String
    let runDirectory: String
    // directories in the order they are searched by wg-quick
    let configurationDirectories: [String]

    init(prefix customPrefix: String? = nil, systemDirectory: String = "/etc/wireguard",
         runDirectory: String = "/var/run/wireguard")
    {
        prefix = customPrefix ?? WireGuard.defaultPrefixes.first {
            FileManager.default.isExecutableFile(atPath: $0 + "/bin/wg-quick")
        } ?? WireGuard.defaultPrefixes[0]
        wgQuickPath = prefix + "/bin/wg-quick"
        configurationDirectories = [systemDirectory, prefix + "/etc/wireguard"]
        self.runDirectory = runDirectory
    }

    var isInstalled: Bool { return FileManager.default.isExecutableFile(atPath: wgQuickPath) }

    func tunnelNames() -> Set<TunnelName> {
        let files = configurationDirectories.flatMap {
            (try? FileManager.default.contentsOfDirectory(atPath: $0)) ?? []
        }
        return Set(files.filter { $0.hasSuffix(".conf") }.map { String($0.dropLast(5)) }.filter(isValidTunnelName))
    }

    // wg-quick stores the name of the interface when a tunnel is connected
    func interface(of name: TunnelName) -> TunnelInterface? {
        return (try? String(contentsOfFile: "\(runDirectory)/\(name).name", encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func configuration(of name: TunnelName) -> String {
        for directory in configurationDirectories {
            if let text = try? String(contentsOfFile: "\(directory)/\(name).conf", encoding: .utf8) {
                return WireGuard.publicConfiguration(text)
            }
        }
        return ""
    }

    // Any process can ask the helper for configurations, so only pass on what is needed for display
    // instead of trying to remove everything that is secret (eg: keys, but also commands can contain credentials).
    static func publicConfiguration(_ text: String) -> String {
        return text.components(separatedBy: .newlines).filter {
            $0.range(of: "^\\s*(\\[|(Address|Endpoint|AllowedIPs)\\s*=)",
                     options: [.regularExpression, .caseInsensitive]) != nil
        }.joined(separator: "\n")
    }

    func peerStatus() -> [TunnelInterface: [String: [Double]]] {
        guard let result = try? run("/bin/wg", ["show", "all", "dump"]), result.status == 0 else { return [:] }
        return WireGuard.peerStatus(fromDump: result.output)
    }

    // The dump also contains keys, so only take what is needed. Peers are identified by their allowed IPs as
    // these are unique within a tunnel.
    static func peerStatus(fromDump dump: String) -> [TunnelInterface: [String: [Double]]] {
        var status: [TunnelInterface: [String: [Double]]] = [:]
        for line in dump.components(separatedBy: "\n") {
            // interface, public key, preshared key, endpoint, allowed IPs, handshake, received, sent, keepalive
            let fields = line.components(separatedBy: "\t")
            guard fields.count == 9, let handshake = Double(fields[5]), let sent = Double(fields[7]) else { continue }
            let allowedIPs = fields[4].components(separatedBy: ",").sorted().joined(separator: ",")
            status[fields[0], default: [:]][allowedIPs] = [handshake, sent]
        }
        return status
    }

    // returns an error message, or nil on success
    func setTunnel(_ name: TunnelName, connected: Bool) -> String? {
        guard isValidTunnelName(name) else { return "Invalid tunnel name." }
        guard isInstalled else { return "\(wgQuickPath) was not found." }

        do {
            let result = try run("/bin/wg-quick", [connected ? "up" : "down", name])
            return result.status == 0 ? nil : result.output
        } catch {
            return error.localizedDescription
        }
    }

    private func run(_ command: String, _ arguments: [String]) throws -> (status: Int32, output: String) {
        let output = Pipe()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: prefix + command)
        process.arguments = arguments
        // wg-quick requires a newer version of bash than the one included in macOS
        process.environment = ["PATH": "\(prefix)/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"]
        process.standardOutput = output
        process.standardError = output
        try process.run()
        // read before waiting, as the process blocks when the pipe is full
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return (process.terminationStatus, text)
    }
}
