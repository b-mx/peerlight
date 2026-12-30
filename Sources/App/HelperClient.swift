// Connection to the privileged helper

import Foundation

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
        // without the previous helper, as that one uses files that aren't protected
        try runPrivileged(setupScript() + helperInstallScript(source: source), prompt: "Peerlight wants to install its helper.")
    }
}
