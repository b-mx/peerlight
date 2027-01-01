// Read configurations from files, or from a ZIP file like the one the WireGuard app exports

import Foundation

// a real configuration is much smaller, this is to not run out of memory
private let sizeLimit = 1_000_000

// names come from the files, so they can be invalid as tunnel name
func configurationFiles(in url: URL, _ problems: inout [String]) -> [(name: TunnelName, contents: String)] {
    var files: [(path: String, data: Data?)] = [(url.lastPathComponent, nil)]
    if url.pathExtension.lowercased() == "zip" {
        // keys are never written to disk this way, and names in the ZIP file can't point to other places
        let names = String(decoding: unzip(["-Z1", url.path], limit: sizeLimit) ?? Data(), as: UTF8.self)
            .components(separatedBy: "\n")
            // macOS adds a hidden copy with attributes for each file
            .filter { $0.lowercased().hasSuffix(".conf") && !$0.hasPrefix("__MACOSX/") }
        if names.isEmpty { problems.append("\(url.lastPathComponent): No configurations found.") }
        files = names.map { ($0, unzip(["-p", url.path, zipPattern($0)], limit: sizeLimit)) }
    } else {
        let file = try? FileHandle(forReadingFrom: url)
        files[0].data = file?.readData(ofLength: sizeLimit + 1)
    }

    return files.compactMap { path, data in
        let file = (path as NSString).lastPathComponent, name = (file as NSString).deletingPathExtension
        guard let data = data, data.count <= sizeLimit, let text = String(data: data, encoding: .utf8) else {
            problems.append("\(file): This is not a text file.")
            return nil
        }
        // wg-quick does not handle Windows line endings
        return (name, text.replacingOccurrences(of: "\r\n", with: "\n"))
    }
}

// as close to the name of the file as possible
func suggestedTunnelName(_ name: String) -> TunnelName {
    return String(name.map { isValidTunnelName(String($0)) ? $0 : "-" }.prefix(15))
}

// Names are patterns to unzip. Putting special characters in a set matches them as they are, also a - that would
// otherwise start an option.
func zipPattern(_ name: String) -> String {
    return name.map { "-*?[".contains($0) ? "[\($0)]" : $0 == "\\" ? "\\\\" : String($0) }.joined()
}

private func unzip(_ arguments: [String], limit: Int) -> Data? {
    let output = Pipe(), process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
    process.arguments = arguments
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return nil }
    let data = output.fileHandleForReading.readData(ofLength: limit + 1)
    if data.count > limit { process.terminate() }
    process.waitUntilExit()
    return process.terminationStatus == 0 || data.count > limit ? data : nil
}
