// Run commands as root, after the user authorized this in the standard macOS dialog

import Foundation

enum PrivilegedError: Error {
    case cancelled
    case failed(String)
}

func shellQuoted(_ text: String) -> String {
    return "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

func appleScript(running script: String, prompt: String) -> String {
    func quoted(_ text: String) -> String {
        return "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
    return "do shell script \(quoted(script)) with prompt \(quoted(prompt)) "
        + "with administrator privileges without altering line endings"
}

// must be called from the main thread, returns the output of the script
@discardableResult
func runPrivileged(_ script: String, prompt: String) throws -> String {
    var error: NSDictionary?
    let result = NSAppleScript(source: appleScript(running: script, prompt: prompt))?.executeAndReturnError(&error)
    if let error = error {
        if error[NSAppleScript.errorNumber] as? Int == Int(userCanceledErr) { throw PrivilegedError.cancelled }
        throw PrivilegedError.failed(error[NSAppleScript.errorMessage] as? String ?? "Unknown error")
    }
    return result?.stringValue ?? ""
}
