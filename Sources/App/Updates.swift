// Check GitHub for a new version. Nothing is installed, and nothing about the user or tunnels is sent.

import Cocoa
import UserNotifications

let installedVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"

func isNewer(_ version: String, than other: String) -> Bool {
    return version.compare(other, options: .numeric) == .orderedDescending
}

// version of a release as described by GitHub, only complete versions like v1.2.3 are accepted
func releaseVersion(from data: Data) -> String? {
    struct Release: Decodable { let tag_name: String }
    guard let tag = try? JSONDecoder().decode(Release.self, from: data).tag_name,
          tag.range(of: #"^v[0-9]+\.[0-9]+\.[0-9]+\z"#, options: .regularExpression) != nil else { return nil }
    return String(tag.dropFirst())
}

// the latest release never is a draft or pre-release, completion is called on the main thread
func fetchLatestVersion(completion: @escaping (Result<String, Error>) -> Void) {
    let url = URL(string: "https://api.github.com/repos/b-mx/peerlight/releases/latest")!
    let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
    URLSession.shared.dataTask(with: request) { data, response, error in
        let result: Result<String, Error>
        if let error = error {
            result = .failure(error)
        } else if (response as? HTTPURLResponse)?.statusCode == 200, let version = data.flatMap(releaseVersion) {
            result = .success(version)
        } else {
            result = .failure(URLError(.badServerResponse))
        }
        DispatchQueue.main.async { completion(result) }
    }.resume()
}

// automatic checks are a day apart, also when the clock was set back
func isUpdateCheckDue(last: Date?, now: Date) -> Bool {
    return last.map { abs(now.timeIntervalSince($0)) >= 24 * 60 * 60 } ?? true
}

func showUpdate(_ version: String) {
    // Homebrew itself looks for new versions only once a day, so ask it to
    let command = "brew update && brew upgrade peerlight && peerlight"
    let isFromHomebrew = ["/opt/homebrew", "/usr/local"]
        .contains { FileManager.default.fileExists(atPath: $0 + "/opt/peerlight") }
    let how = isFromHomebrew ? "Run this in Terminal to update:\n\n\(command)"
        : "Run this in the folder you installed Peerlight from:\n\ngit pull && just install"
    let buttons = (isFromHomebrew ? ["Copy Command"] : []) + ["Show Changes", "Later"]
    let button = showAlert("Peerlight \(version) is available", "You have version \(installedVersion). \(how)",
                           buttons: buttons)
    switch buttons[button] {
    case "Copy Command":
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
    case "Show Changes":
        NSWorkspace.shared.open(URL(string: "https://github.com/b-mx/peerlight/releases/tag/v\(version)")!)
    default: break
    }
}

// macOS asks the user to allow notifications the first time, the panel shows the update either way
func notifyAboutUpdate(_ version: String) {
    let center = UNUserNotificationCenter.current()
    center.requestAuthorization(options: [.alert]) { isAllowed, error in
        if let error = error { NSLog("Notifications: \(error)") }
        guard isAllowed else { return }
        let content = UNMutableNotificationContent()
        content.title = "Peerlight \(version) is available"
        content.body = "Click to see how to update."
        center.add(UNNotificationRequest(identifier: "update", content: content, trigger: nil))
    }
}
