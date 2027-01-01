// Import, edit and delete tunnel configuration files
//
// Configuration files are only accessible by root. These operations are deliberately not provided by the helper:
// it accepts connections from any local process, and as wg-quick runs commands from the configuration (eg: PostUp)
// as root, being able to write configurations equals having root. Instead the user authorizes them via macOS.

import Cocoa

enum ConfigurationAction {
    case read, delete
    // path to a file containing the new configuration, contents are not passed as argument because
    // those are visible to other users and configurations contain private keys
    case create(from: String), replace(from: String)
}

// Shell script performing the action, new files are created in the last directory
func configurationScript(_ action: ConfigurationAction, name: String,
                         directories: [String]) -> String
{
    let find = """
    set -e
    file=
    for dir in \(directories.map(shellQuoted).joined(separator: " ")); do
      if [ -z "$file" ] && [ -e "$dir"/\(shellQuoted(name)).conf ]; then file="$dir"/\(shellQuoted(name)).conf; fi
    done

    """
    let mustExist = "[ -n \"$file\" ] || { echo 'Configuration file not found.' >&2; exit 1; }\n"
    // write to a temporary file first, to never end up with a partial configuration
    let temporary = "new=$(mktemp \"$dir/.import.XXXXXX\")\ntrap 'rm -f \"$new\"' EXIT\n"

    switch action {
    case .read:
        return find + mustExist + "cat \"$file\""
    case .delete:
        return find + mustExist + "rm \"$file\""
    case let .create(source):
        return find + "[ -z \"$file\" ] || { echo 'A configuration with this name already exists.' >&2; exit 1; }\n"
            + "mkdir -p \"$dir\"\n" + temporary
            + "cat \(shellQuoted(source)) > \"$new\"\nmv \"$new\" \"$dir\"/\(shellQuoted(name)).conf"
    case let .replace(source):
        // copy first to preserve ownership and permissions
        return find + mustExist + "dir=$(dirname \"$file\")\n" + temporary
            + "cp -p \"$file\" \"$new\"\ncat \(shellQuoted(source)) > \"$new\"\nmv \"$new\" \"$file\""
    }
}

// Import several configurations with a single authorization. One that fails doesn't stop the others, the output
// describes what went wrong.
func importScript(_ files: [(name: TunnelName, path: String)], directories: [String]) -> String {
    return files.map { name, path in
        let script = configurationScript(.create(from: path), name: name, directories: directories)
        return "error=$(/bin/sh -c \(shellQuoted(script)) 2>&1) || echo \(shellQuoted(name + ":")) \"$error\""
    }.joined(separator: "\n")
}

// Provide contents to body as files only readable by the current user
@discardableResult
func withTemporaryFiles<T>(_ contents: [String], _ body: ([String]) throws -> T) throws -> T {
    let paths = contents.map { _ in (NSTemporaryDirectory() as NSString).appendingPathComponent(UUID().uuidString) }
    defer { paths.forEach { try? FileManager.default.removeItem(atPath: $0) } }
    for (path, text) in zip(paths, contents) {
        guard FileManager.default.createFile(atPath: path, contents: text.data(using: .utf8),
                                             attributes: [.posixPermissions: 0o600])
        else { throw PrivilegedError.failed("Could not write temporary file.") }
    }
    return try body(paths)
}

// Text view for configuration files with live syntax highlighting and validation
class ConfigurationTextView: NSTextView {
    // called with the current syntax when the text changes
    var onSyntaxChange: ((ConfigurationSyntax) -> Void)?
    var connected = false

    override func didChangeText() {
        super.didChangeText()
        updateSyntax()
    }

    // temporary attributes are used as these don't affect the text itself or undo
    func updateSyntax() {
        guard let layoutManager = layoutManager else { return }
        let syntax = ConfigurationSyntax(string, connected: connected)

        layoutManager.setTemporaryAttributes([:], forCharacterRange: NSRange(location: 0,
                                                                             length: (string as NSString).length))
        for token in syntax.tokens {
            layoutManager.addTemporaryAttribute(.foregroundColor, value: color(for: token.kind),
                                                forCharacterRange: token.range)
        }
        for issue in syntax.issues where issue.range.length > 0 {
            layoutManager.addTemporaryAttributes([
                .underlineStyle: NSUnderlineStyle.thick.rawValue,
                .underlineColor: issue.isError ? NSColor.systemRed : NSColor.systemOrange,
                .toolTip: issue.message,
            ], forCharacterRange: issue.range)
        }
        onSyntaxChange?(syntax)
    }

    private func color(for kind: ConfigurationToken.Kind) -> NSColor {
        switch kind {
        case .section: return .systemPurple
        case .key: return .systemBlue
        case .value: return .textColor
        case .command: return .systemBrown
        case .comment: return .secondaryLabelColor
        }
    }
}

// describe the first few issues, errors first
func issueSummary(_ issues: [ConfigurationIssue]) -> String {
    if issues.isEmpty { return "✓ No problems found" }
    let limit = 3
    let sorted = issues.filter { $0.isError } + issues.filter { !$0.isError }
    var lines = sorted.prefix(limit).map { "\($0.isError ? "✗" : "⚠") Line \($0.line): \($0.message)" }
    if sorted.count > limit { lines[limit - 1] += "  (+\(sorted.count - limit) more)" }
    return lines.joined(separator: "\n")
}

func tunnelNameDialog(file: String, suggestion: TunnelName, problem: String? = nil) -> (NSAlert, NSTextField) {
    let field = NSTextField(string: suggestion)
    field.frame = NSRect(x: 0, y: 0, width: 230, height: 24)
    field.setAccessibilityLabel("Name of the tunnel")

    let alert = NSAlert()
    alert.messageText = "Choose a name for this tunnel"
    alert.informativeText = problem ?? "“\(file)” can't be used. WireGuard allows at most 15 characters: letters, numbers "
        + "and _ = + . -"
    alert.accessoryView = field
    alert.addButton(withTitle: "Import")
    alert.addButton(withTitle: "Skip")
    alert.window.initialFirstResponder = field
    return (alert, field)
}

func configurationEditor(name: String, text: String, connected: Bool) -> (NSAlert, ConfigurationTextView) {
    let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 520, height: 300))
    scrollView.hasVerticalScroller = true
    scrollView.borderType = .bezelBorder

    let textView = ConfigurationTextView(frame: NSRect(origin: .zero, size: scrollView.contentSize))
    textView.autoresizingMask = .width
    textView.isRichText = false
    textView.allowsUndo = true
    textView.font = NSFont.userFixedPitchFont(ofSize: 12)
    // "smart" replacements would break the configuration
    textView.isAutomaticQuoteSubstitutionEnabled = false
    textView.isAutomaticDashSubstitutionEnabled = false
    textView.isAutomaticTextReplacementEnabled = false
    textView.isAutomaticSpellingCorrectionEnabled = false
    textView.isContinuousSpellCheckingEnabled = false
    textView.setAccessibilityLabel("Configuration of \(name)")
    textView.string = text
    scrollView.documentView = textView

    let status = NSTextField(frame: NSRect(x: 0, y: 0, width: 520, height: 52))
    status.isEditable = false
    status.isBordered = false
    status.drawsBackground = false
    status.font = NSFont.systemFont(ofSize: 11)
    textView.connected = connected
    textView.onSyntaxChange = { status.stringValue = issueSummary($0.issues) }
    textView.updateSyntax()

    scrollView.setFrameOrigin(NSPoint(x: 0, y: 58))
    let container = NSView(frame: NSRect(x: 0, y: 0, width: 520, height: 358))
    container.addSubview(scrollView)
    container.addSubview(status)

    let alert = NSAlert()
    alert.messageText = "Edit \(name)"
    alert.informativeText = connected ? "Changes take effect the next time this tunnel is connected." : ""
    alert.accessoryView = container
    alert.addButton(withTitle: "Save")
    alert.addButton(withTitle: "Cancel")
    alert.window.initialFirstResponder = textView
    return (alert, textView)
}

extension AppDelegate {
    @discardableResult
    private func runScript(_ action: ConfigurationAction, name: TunnelName) throws -> String {
        let prompt: String
        switch action {
        case .read: prompt = "Peerlight wants to open the configuration of \(name)."
        case .create: prompt = "Peerlight wants to import \(name)."
        case .replace: prompt = "Peerlight wants to save the configuration of \(name)."
        case .delete: prompt = "Peerlight wants to remove \(name)."
        }
        return try runPrivileged(configurationScript(action, name: name, directories: configurationDirectories),
                                 prompt: prompt)
    }

    // ask for another name when the one of the file can't be used, nil to skip the file
    private func validName(_ name: String, isTaken: (TunnelName) -> Bool) -> TunnelName? {
        var result = name
        while !isValidTunnelName(result) || (result != name && isTaken(result)) {
            let problem = isValidTunnelName(result) ? "A tunnel named \(result) already exists." : nil
            let (alert, field) = tunnelNameDialog(file: name, suggestion: problem == nil ? suggestedTunnelName(result) : result,
                                                  problem: problem)
            guard alert.runModal() == .alertFirstButtonReturn else { return nil }
            result = field.stringValue.trimmingCharacters(in: .whitespaces)
        }
        return result
    }

    func importConfigurations() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.message = "Select WireGuard configuration files, or a ZIP file exported by the WireGuard app"
        panel.prompt = "Import"
        panel.allowedFileTypes = ["conf", "zip"]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }

        var accepted: [(name: TunnelName, contents: String)] = [], problems: [String] = []
        for var file in panel.urls.flatMap({ configurationFiles(in: $0, &problems) }) {
            let isTaken = { name in self.tunnels.contains { $0.name == name } || accepted.contains { $0.name == name } }
            guard let name = validName(file.name, isTaken: isTaken) else { continue }
            file.name = name
            if isTaken(name) {
                problems.append("\(file.name): A tunnel with this name already exists.")
            } else if acceptConfiguration(file.name, file.contents) {
                accepted.append(file)
            }
        }
        if !accepted.isEmpty {
            attempt("Failed to import") {
                let output = try withTemporaryFiles(accepted.map { $0.contents }) { paths in
                    try runPrivileged(importScript(Array(zip(accepted.map { $0.name }, paths)),
                                                   directories: configurationDirectories),
                                      prompt: accepted.count == 1 ? "Peerlight wants to import \(accepted[0].name)."
                                          : "Peerlight wants to import \(accepted.count) tunnels.")
                }
                if !output.isEmpty { problems.append(output) }
            }
        }
        if !problems.isEmpty { showAlert("Not everything was imported", problems.joined(separator: "\n\n")) }
        updateState()
    }

    // the user decides about errors and commands
    func acceptConfiguration(_ name: TunnelName, _ contents: String) -> Bool {
        let syntax = ConfigurationSyntax(contents)
        guard acceptErrors(syntax, "\(name) has errors", button: "Import Anyway") else { return false }
        return syntax.commands.isEmpty || confirm(
            "\(name) contains commands", "These will run as root when the tunnel is connected or disconnected. "
                + "Only import this file if you trust its source.\n\n" + syntax.commands.joined(separator: "\n"),
            button: "Import"
        )
    }

    // selecting is the text to select when the editor opens
    func edit(_ tunnel: Tunnel, selecting selection: String? = nil) {
        let name = tunnel.name
        NSApp.activate(ignoringOtherApps: true)

        var original = ""
        guard attempt("Failed to read \(name)", {
            original = try runScript(.read, name: name)
        }) else { return }

        // keep presenting the editor until saved or cancelled, to not lose changes on errors
        var text = original
        while true {
            let (alert, textView) = configurationEditor(name: name, text: text, connected: tunnel.isConnected)
            if let range = selection.map({ (text as NSString).range(of: $0) }), range.location != NSNotFound {
                textView.setSelectedRange(range)
                textView.scrollRangeToVisible(range)
            }
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            text = textView.string
            if text == original { return }

            guard acceptErrors(ConfigurationSyntax(text), "\(name) has errors", button: "Save Anyway") else { continue }
            let saved = attempt("Failed to save \(name)") {
                try withTemporaryFiles([text]) {
                    try self.runScript(.replace(from: $0[0]), name: name)
                }
            }
            if saved { break }
        }
        updateState()
    }

    func remove(_ tunnel: Tunnel) {
        let name = tunnel.name

        // wg-quick needs the configuration file to bring the tunnel down
        guard !tunnel.isConnected else {
            showAlert("Failed to remove \(name)", "Turn the tunnel off first.")
            return
        }
        guard confirm("Remove \(name)?", "The configuration file, including its private key, is permanently deleted.",
                      button: "Remove tunnel") else { return }

        let deleted = attempt("Failed to remove \(name)") {
            try runScript(.delete, name: name)
        }
        if deleted {
            connectAtLaunch.removeAll { $0 == name }
            wiFiRules[name] = nil
            openTunnels.removeAll { $0 == name }
        }
        updateState()
    }

    // WireGuard itself has the final say, so errors can be ignored
    private func acceptErrors(_ syntax: ConfigurationSyntax, _ title: String, button: String) -> Bool {
        if syntax.errors.isEmpty { return true }
        return confirm(title, "The tunnel will probably fail to connect.\n\n" + issueSummary(syntax.errors),
                       button: button)
    }
}
