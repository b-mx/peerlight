// Interface with wg and wg-quick

import Foundation

struct WireGuard {
    let tools: String
    let runDirectory: String
    let configurationDirectory: String
    // who can change configurations, besides root
    let owner: uid_t

    init(tools: String = HelperConstants.tools, configurationDirectory: String = HelperConstants.configurations,
         runDirectory: String = "/var/run/wireguard", owner: uid_t = 0)
    {
        self.tools = tools
        self.configurationDirectory = configurationDirectory
        self.runDirectory = runDirectory
        self.owner = owner
    }

    var isInstalled: Bool { return FileManager.default.isExecutableFile(atPath: tools + "/bin/wg-quick") }

    // Path of a configuration, nil if others than root can change it. It decides what runs as root, so this includes
    // every directory it is in, as these could be replaced.
    func configurationPath(of name: TunnelName) -> String? {
        guard isValidTunnelName(name), let directory = realpath(configurationDirectory, nil) else { return nil }
        defer { free(directory) }
        let file = String(cString: directory) + "/\(name).conf"
        var path = file
        while true {
            var info = stat()
            guard lstat(path, &info) == 0, info.st_uid == 0 || info.st_uid == owner, info.st_mode & 0o022 == 0,
                  info.st_mode & S_IFMT == (path == file ? S_IFREG : S_IFDIR) else { return nil }
            if path == "/" { return file }
            path = (path as NSString).deletingLastPathComponent
        }
    }

    func tunnelNames() -> Set<TunnelName> {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: configurationDirectory)) ?? []
        return Set(files.filter { $0.hasSuffix(".conf") }.map { String($0.dropLast(5)) }
            .filter { configurationPath(of: $0) != nil })
    }

    // wg-quick stores the name of the interface when a tunnel is connected
    func interface(of name: TunnelName) -> TunnelInterface? {
        return (try? String(contentsOfFile: "\(runDirectory)/\(name).name", encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func configuration(of name: TunnelName) -> String {
        return WireGuard.publicConfiguration(completeConfiguration(of: name))
    }

    // contains secrets, so this should not leave the helper
    private func completeConfiguration(of name: TunnelName) -> String {
        return configurationPath(of: name).flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? ""
    }

    // Any process can ask the helper for configurations, so only pass on what is needed for display
    // instead of trying to remove everything that is secret (eg: keys, but also commands can contain credentials).
    static func publicConfiguration(_ text: String) -> String {
        return text.components(separatedBy: .newlines).compactMap { line in
            let matches = { line.range(of: "^\\s*" + $0, options: [.regularExpression, .caseInsensitive]) != nil }
            // only whether there is a key, one that is all zeros is the same as none
            if matches("PresharedKey\\s*=\\s*(?!A{43}=)[^\\s#]") { return "PresharedKey = hidden" }
            return matches("(\\[|(Address|Table|Endpoint|AllowedIPs)\\s*=)") ? line : nil
        }.joined(separator: "\n")
    }

    func peerStatus() -> [TunnelInterface: [String: [Double]]] {
        guard let result = try? run("wg", ["show", "all", "dump"]), result.status == 0 else { return [:] }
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
            status[fields[0], default: [:]][allowedIPs] = [handshake, sent, fields[2] == "(none)" ? 0 : 1]
        }
        return status
    }

    // Endpoints by public key, as written in the configuration
    static func endpoints(in configuration: String) -> [String: String] {
        var endpoints: [String: String] = [:]
        var key: String?, endpoint: String?
        for line in configuration.components(separatedBy: .newlines) + ["["] {
            let text = line.components(separatedBy: "#")[0].trimmingCharacters(in: .whitespaces)
            if text.hasPrefix("[") {
                if let key = key, let endpoint = endpoint { endpoints[key] = endpoint }
                (key, endpoint) = (nil, nil)
            }
            // keys end with =
            guard let separator = text.firstIndex(of: "=") else { continue }
            let value = text[text.index(after: separator)...].trimmingCharacters(in: .whitespaces)
            switch text[..<separator].trimmingCharacters(in: .whitespaces).lowercased() {
            case "publickey": key = value
            case "endpoint": endpoint = value
            default: break
            }
        }
        return endpoints
    }

    // Any process can ask for this. So endpoints only come from the configuration, and peers that work are left alone.
    // ponytail: a tunnel that routes everything or has its own DNS normally can't look up names while it is down, and
    // wg-quick only adds the route to a new endpoint on the next network change. These need to be connected again,
    // which is left to the user as traffic would go outside of the tunnel in the meantime.
    func refreshEndpoints(of name: TunnelName, now: Date) {
        guard isValidTunnelName(name), let interface = interface(of: name),
              let dump = try? run("wg", ["show", interface, "dump"]), dump.status == 0 else { return }
        let endpoints = WireGuard.endpoints(in: completeConfiguration(of: name))
        for line in dump.output.components(separatedBy: "\n") {
            // public key, preshared key, endpoint, allowed IPs, handshake, received, sent, keepalive
            let fields = line.components(separatedBy: "\t")
            guard fields.count == 8, let endpoint = endpoints[fields[0]], let handshake = Double(fields[4]),
                  now.timeIntervalSince1970 - handshake > 180 else { continue }
            _ = try? run("wg", ["set", interface, "peer", fields[0], "endpoint", endpoint])
        }
    }

    // returns an error message, or nil on success
    func setTunnel(_ name: TunnelName, connected: Bool) -> String? {
        guard isValidTunnelName(name) else { return "Invalid tunnel name." }
        guard isInstalled else { return "The WireGuard tools are not installed." }
        guard let path = configurationPath(of: name) else { return "The configuration was not found, or is not protected." }

        do {
            let result = try run("bash", [tools + "/bin/wg-quick", connected ? "up" : "down", path])
            return result.status == 0 ? nil : result.output
        } catch {
            return error.localizedDescription
        }
    }

    // only runs the copies, see Setup.swift
    private func run(_ tool: String, _ arguments: [String]) throws -> (status: Int32, output: String) {
        let output = Pipe()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "\(tools)/bin/\(tool)")
        process.arguments = arguments
        // Homebrew and MacPorts are left out on purpose, commands in configurations need a complete path to use these
        process.environment = ["PATH": "\(tools)/bin:/usr/bin:/bin:/usr/sbin:/sbin"]
        // the app tries again by itself, only connecting should wait for DNS
        if tool == "wg" { process.environment?["WG_ENDPOINT_RESOLUTION_RETRIES"] = "1" }
        process.standardOutput = output
        process.standardError = output
        try process.run()
        // read before waiting, as the process blocks when the pipe is full
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return (process.terminationStatus, text)
    }
}
