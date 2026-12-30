import Foundation

let helper = Helper(wireGuard: WireGuard())
let listener = NSXPCListener(machServiceName: HelperConstants.label)
listener.delegate = helper
listener.resume()
RunLoop.main.run()
