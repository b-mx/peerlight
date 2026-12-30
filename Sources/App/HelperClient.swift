// Connection to the privileged helper, and its installation

import Foundation

// Script to install the helper as launchd service. launchd starts it when the app connects.
func helperInstallScript(source: String) -> String {
    let label = HelperConstants.label
    let plist = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
        <key>Label</key><string>\(label)</string>
        <key>Program</key><string>/Library/PrivilegedHelperTools/\(label)</string>
        <key>MachServices</key><dict><key>\(label)</key><true/></dict>
    </dict>
    </plist>
    """
    return """
    set -e
    helper=/Library/PrivilegedHelperTools/\(label)
    plist=/Library/LaunchDaemons/\(label).plist
    launchctl bootout system/\(label) 2>/dev/null || true
    mkdir -p /Library/PrivilegedHelperTools
    rm -f "$helper" "$plist"
    cp -X \(shellQuoted(source)) "$helper"
    printf '%s' \(shellQuoted(plist)) > "$plist"
    chown root:wheel "$helper" "$plist"
    chmod 755 "$helper"
    chmod 644 "$plist"
    # stopping the previous helper can take a moment
    for attempt in 1 2 3 4 5; do
      if launchctl bootstrap system "$plist"; then exit 0; fi
      sleep 1
    done
    exit 1
    """
}

class HelperClient: NSObject, AppProtocol {
    var onStateChanged: () -> Void = {}
    private var connection: NSXPCConnection?

    // called by the helper
    func stateChanged() {
        DispatchQueue.main.async { self.onStateChanged() }
    }

    // Call a method of the helper. Either the method replies, or onError is called. Both not on the main thread.
    func call(onError: @escaping (Error) -> Void = { NSLog("Helper: \($0)") }, _ body: (HelperProtocol) -> Void) {
        let connection = self.connection ?? connect()
        if let helper = connection.remoteObjectProxyWithErrorHandler(onError) as? HelperProtocol { body(helper) }
    }

    private func connect() -> NSXPCConnection {
        let new = NSXPCConnection(machServiceName: HelperConstants.label, options: .privileged)
        new.remoteObjectInterface = NSXPCInterface(with: HelperProtocol.self)
        new.exportedInterface = NSXPCInterface(with: AppProtocol.self)
        new.exportedObject = self
        new.invalidationHandler = { [weak self, weak new] in
            DispatchQueue.main.async {
                if self?.connection === new { self?.connection = nil }
            }
        }
        new.resume()
        connection = new
        return new
    }

    // completion is called on the main thread
    func isUpToDate(completion: @escaping (Bool) -> Void) {
        func complete(_ version: String?) {
            DispatchQueue.main.async { completion(version == HelperConstants.version) }
        }
        call(onError: { _ in complete(nil) }, { $0.getVersion { complete($0) } })
    }

    func install() throws {
        connection?.invalidate()
        connection = nil
        let source = Bundle.main.bundlePath + "/Contents/Helpers/" + HelperConstants.label
        try runPrivileged(helperInstallScript(source: source), prompt: "Peerlight wants to install its helper.")
    }
}
