// Syntax highlighting and validation of tunnel configuration files, following the rules of `wg` and `wg-quick`

import Foundation

struct ConfigurationIssue {
    let line: Int
    let range: NSRange
    let message: String
    // warnings are accepted by WireGuard, but probably not what is intended
    let isError: Bool
}

struct ConfigurationToken {
    enum Kind { case section, key, value, command, comment }

    let kind: Kind
    let range: NSRange
}

struct ConfigurationSyntax {
    private(set) var tokens: [ConfigurationToken] = []
    private(set) var issues: [ConfigurationIssue] = []

    var errors: [ConfigurationIssue] { return issues.filter { $0.isError } }

    // shell commands that will be run as root when bringing the tunnel up or down
    private(set) var commands: [String] = []

    private enum Section: String {
        case interface = "Interface", peer = "Peer"
    }

    // returns a description of the problem if the value is not valid
    private typealias Validator = (String) -> String?

    private static let commandKeys: Set = ["preup", "postup", "predown", "postdown"]

    private static let validators: [Section: [String: Validator]] = [
        .interface: [
            "privatekey": validateKey, "address": validateAddresses, "listenport": { validateNumber($0, 0 ... 65535) },
            "fwmark": validateFwMark, "mtu": { validateNumber($0, 1 ... 65535) }, "dns": validateNotEmpty,
            "table": validateNotEmpty, "saveconfig": validateBoolean, "preup": validateNotEmpty,
            "postup": validateNotEmpty, "predown": validateNotEmpty, "postdown": validateNotEmpty,
        ],
        .peer: [
            "publickey": validateKey, "presharedkey": validateKey, "endpoint": validateEndpoint,
            "allowedips": { $0.isEmpty ? nil : validateAddresses($0) },
            "persistentkeepalive": { $0.lowercased() == "off" ? nil : validateNumber($0, 0 ... 65535) },
        ],
    ]

    // connected: if the tunnel of this configuration is currently up
    init(_ text: String, connected: Bool = false) {
        let source = text as NSString
        var section: Section?
        var sectionLine = (number: 1, range: NSRange(location: 0, length: 0))
        var sectionKeys = Set<String>()
        var hasInterface = false
        var number = 0
        var position = 0

        func finishSection() {
            if section == .interface, !sectionKeys.contains("privatekey") {
                // valid if the key is set from PostUp
                add("[Interface] has no PrivateKey", at: sectionLine, isError: false)
            }
            if section == .peer, !sectionKeys.contains("publickey") {
                add("[Peer] has no PublicKey", at: sectionLine)
            }
        }

        while position < source.length {
            number += 1
            var end = 0, contentsEnd = 0
            source.getLineStart(nil, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: position, length: 0))
            let lineRange = NSRange(location: position, length: contentsEnd - position)
            position = end

            let comment = source.range(of: "#", options: [], range: lineRange)
            var content = lineRange
            if comment.location != NSNotFound { content.length = comment.location - lineRange.location }
            let equals = source.range(of: "=", options: [], range: content)
            let keyEnd = equals.location == NSNotFound ? NSMaxRange(content) : equals.location
            let keyRange = source.trimmed(NSRange(location: content.location, length: keyEnd - content.location))
            let key = source.substring(with: keyRange)
            let isCommand = ConfigurationSyntax.commandKeys.contains(key.lowercased())

            // wg-quick passes everything after the = to the shell, including #
            if isCommand, equals.location != NSNotFound {
                content = lineRange
            } else if comment.location != NSNotFound {
                tokens.append(ConfigurationToken(kind: .comment, range: NSRange(
                    location: comment.location, length: contentsEnd - comment.location
                )))
            }

            let line = (number: number, range: source.trimmed(content))
            if line.range.length == 0 { continue }

            if key.hasPrefix("[") {
                finishSection()
                sectionLine = line
                sectionKeys = []
                tokens.append(ConfigurationToken(kind: .section, range: line.range))
                switch source.substring(with: line.range).lowercased() {
                case "[interface]":
                    if hasInterface { add("Only one [Interface] section is allowed", at: line) }
                    section = .interface
                    hasInterface = true
                case "[peer]":
                    section = .peer
                default:
                    section = nil
                    add("Unknown section, expected [Interface] or [Peer]", at: line)
                }
                continue
            }

            guard equals.location != NSNotFound, !key.isEmpty else {
                add("Expected: Key = Value", at: line)
                continue
            }

            let valueRange = source.trimmed(NSRange(location: NSMaxRange(equals),
                                                    length: NSMaxRange(content) - NSMaxRange(equals)))
            let value = source.substring(with: valueRange)
            tokens.append(ConfigurationToken(kind: .key, range: keyRange))
            tokens.append(ConfigurationToken(kind: isCommand ? .command : .value, range: valueRange))

            sectionKeys.insert(key.lowercased())
            if isCommand { commands.append(source.substring(with: line.range)) }

            // keys in an unknown section can't be validated, the section itself is already reported
            guard let current = section else {
                if sectionLine.range.length == 0 { add("\(key) is not in a section", at: (number, keyRange)) }
                continue
            }
            guard let validate = ConfigurationSyntax.validators[current]![key.lowercased()] else {
                let other: Section = current == .interface ? .peer : .interface
                let isMisplaced = ConfigurationSyntax.validators[other]![key.lowercased()] != nil
                add(isMisplaced ? "\(key) belongs in [\(other.rawValue)]" : "Unknown key \(key)",
                    at: (number, keyRange))
                continue
            }
            if let problem = validate(value) {
                add("\(key): \(problem)", at: (number, valueRange.length > 0 ? valueRange : keyRange))
            } else if connected, key.lowercased() == "saveconfig", value.lowercased() == "true" {
                add("SaveConfig is on: disconnecting this tunnel will overwrite your changes", at: line, isError: false)
            }
        }
        finishSection()
        if !hasInterface { add("There is no [Interface] section", at: (1, NSRange(location: 0, length: 0))) }
    }

    private mutating func add(_ message: String, at line: (number: Int, range: NSRange), isError: Bool = true) {
        issues.append(ConfigurationIssue(line: line.number, range: line.range, message: message, isError: isError))
    }
}

extension NSString {
    // shrink range to exclude surrounding whitespace
    func trimmed(_ range: NSRange) -> NSRange {
        let visible = CharacterSet.whitespaces.inverted
        let first = rangeOfCharacter(from: visible, options: [], range: range)
        guard first.location != NSNotFound else { return NSRange(location: range.location, length: 0) }
        let last = rangeOfCharacter(from: visible, options: .backwards, range: range)
        return NSRange(location: first.location, length: NSMaxRange(last) - first.location)
    }
}

private func validateNotEmpty(_ value: String) -> String? {
    return value.isEmpty ? "value is missing" : nil
}

private func validateNumber(_ value: String, _ range: ClosedRange<Int>) -> String? {
    guard let number = Int(value), range.contains(number) else {
        return "expected a number from \(range.lowerBound) to \(range.upperBound)"
    }
    return nil
}

private func validateBoolean(_ value: String) -> String? {
    return ["true", "false"].contains(value.lowercased()) ? nil : "expected true or false"
}

private func validateFwMark(_ value: String) -> String? {
    let isHex = value.lowercased().hasPrefix("0x")
    let number = isHex ? String(value.dropFirst(2)) : value
    if value.lowercased() == "off" || UInt32(number, radix: isHex ? 16 : 10) != nil { return nil }
    return "expected off, a number or a hexadecimal number starting with 0x"
}

private func validateKey(_ value: String) -> String? {
    guard value.count == 44, Data(base64Encoded: value)?.count == 32 else {
        return "expected a 44 character base64 key"
    }
    return nil
}

// amount of bits, nil if it isn't an address
func addressLength(_ address: String) -> Int? {
    var buffer = in6_addr()
    if inet_pton(AF_INET, address, &buffer) == 1 { return 32 }
    if inet_pton(AF_INET6, address, &buffer) == 1 { return 128 }
    return nil
}

private func validateAddresses(_ value: String) -> String? {
    for item in value.components(separatedBy: ",") {
        let item = item.trimmingCharacters(in: .whitespaces)
        if item.isEmpty { return "address is missing" }
        let parts = item.components(separatedBy: "/")
        guard parts.count <= 2, let length = addressLength(parts[0]) else { return "'\(item)' is not an IP address" }
        if parts.count == 2 {
            guard let mask = Int(parts[1]), 0 ... length ~= mask else {
                return "'\(item)' should have a mask from /0 to /\(length)"
            }
        }
    }
    return nil
}

private func validateEndpoint(_ value: String) -> String? {
    let expected = "expected host:port or [IPv6]:port"
    guard let colon = value.range(of: ":", options: .backwards) else { return expected }
    let host = String(value[..<colon.lowerBound])
    if host.hasPrefix("["), host.hasSuffix("]") {
        guard addressLength(String(host.dropFirst().dropLast())) == 128 else { return expected }
    } else if host.isEmpty || host.rangeOfCharacter(from: CharacterSet(charactersIn: ":/[] \t")) != nil {
        return expected
    }
    return validateNumber(String(value[colon.upperBound...]), 1 ... 65535).map { "port: \($0)" }
}
