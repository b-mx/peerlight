import Foundation

// location of wg-quick can be changed using:
// sudo defaults write io.github.b-mx.peerlight.helper prefix /path
let prefix = UserDefaults(suiteName: HelperConstants.label)?.string(forKey: "prefix")
let helper = Helper(wireGuard: WireGuard(prefix: prefix))
let listener = NSXPCListener(machServiceName: HelperConstants.label)
listener.delegate = helper
listener.resume()
RunLoop.main.run()
