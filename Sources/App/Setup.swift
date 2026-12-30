// Everything the helper uses while it runs as root, and that has to be installed with an administrator password
//
// Homebrew belongs to the user, so any program of that user can change what is in there. The helper runs without asking
// for a password, so it should never use those files directly: it would give these programs root. That is why it has
// copies of the tools, and only uses configurations in a directory that belongs to root.

import CryptoKit
import Foundation

struct SetupLocations {
    var tools = HelperConstants.tools
    var configurations = HelperConstants.configurations
    // Homebrew on Apple Silicon, Homebrew on Intel, MacPorts
    // another one can be set, see README. The script reads this again, from where only root can change it.
    var prefixes = [UserDefaults(suiteName: HelperConstants.label)?.string(forKey: "prefix")].compactMap { $0 }
        + ["/opt/homebrew", "/usr/local", "/opt/local"]
    var owner = "root"

    // The user is asked to run setup again, eg: after Homebrew updated the tools
    var hasOutdatedTools: Bool {
        guard let sources = try? String(contentsOfFile: tools + "/sources", encoding: .utf8) else {
            return prefixes.contains { FileManager.default.isExecutableFile(atPath: $0 + "/bin/wg-quick") }
        }
        // written by shasum: hash, two spaces, path. The copies still work when the original is gone.
        return sources.components(separatedBy: "\n").contains { line in
            guard let separator = line.range(of: "  "),
                  let data = FileManager.default.contents(atPath: String(line[separator.upperBound...])) else { return false }
            return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() != line[..<separator.lowerBound]
        }
    }

    // names of configurations that the helper doesn't use because of where they are, or who can change them
    func unprotectedTunnels(besides known: [TunnelName]) -> [TunnelName] {
        let files = ([configurations] + prefixes.map { $0 + "/etc/wireguard" })
            .flatMap { (try? FileManager.default.contentsOfDirectory(atPath: $0)) ?? [] }
        return Set(files.filter { $0.hasSuffix(".conf") }.map { String($0.dropLast(5)) }.filter(isValidTunnelName))
            .subtracting(known).sorted()
    }
}

// Script to copy the tools and move configurations. Paths of libraries are changed to those of the copies.
func setupScript(_ locations: SetupLocations = SetupLocations()) -> String {
    return """
    set -e
    tools=\(shellQuoted(locations.tools))
    configurations=\(shellQuoted(locations.configurations))
    owner=\(shellQuoted(locations.owner))
    new="$tools.new"
    prefix=$(defaults read /Library/Preferences/\(HelperConstants.label) prefix 2>/dev/null) || prefix=
    for path in \(locations.prefixes.map(shellQuoted).joined(separator: " ")); do
      if [ -z "$prefix" ] && [ -x "$path/bin/wg-quick" ]; then prefix=$path; fi
    done

    # source, and destination within the new directory
    copy() (
      cat "$1" > "$new/$2"
      chmod 755 "$new/$2"
      if [ "$(head -c 2 "$1")" = '#!' ]; then exit 0; fi
      # not as one pipeline, as that would hide a failure of otool and leave libraries that others can change
      otool -L "$new/$2" > "$new/otool.${2##*/}"
      sed -n 's/^\t\\(.*\\) (compat.*/\\1/p' "$new/otool.${2##*/}" > "$new/libraries.${2##*/}"
      # everything uses at least the system library
      if [ ! -s "$new/libraries.${2##*/}" ]; then echo "Can't read the libraries of $1" >&2; exit 1; fi
      while read -r library; do
        name=${library##*/}
        case $library in
          /usr/lib/*|/System/*) continue ;;
          @loader_path/*) file="$(dirname "$1")/${library#@loader_path/}" ;;
          /*) file=$library ;;
          *) echo "Can't copy $library" >&2; exit 1 ;;
        esac
        if [ "lib/$name" = "$2" ]; then
          install_name_tool -id "@loader_path/$name" "$new/$2"
          continue
        fi
        if [ ! -e "$new/lib/$name" ]; then copy "$file" "lib/$name"; fi
        case $2 in lib/*) relative=$name ;; *) relative=../lib/$name ;; esac
        install_name_tool -change "$library" "@loader_path/$relative" "$new/$2"
      done < "$new/libraries.${2##*/}"
      rm "$new/libraries.${2##*/}" "$new/otool.${2##*/}"
      codesign --force --sign - "$new/$2"
    )

    if [ -n "$prefix" ] && [ -x "$prefix/bin/wg-quick" ]; then
      rm -rf "$new"
      mkdir -p "$new/bin" "$new/lib"
      for tool in wg wg-quick wireguard-go bash; do
        copy "$prefix/bin/$tool" "bin/$tool"
        shasum -a 256 "$prefix/bin/$tool" >> "$new/sources"
      done
      chown -R "$owner" "$new"
      chmod -R go-w "$new"
      rm -rf "$tools"
      mv "$new" "$tools"
    fi

    # this can be a link to the directory of Homebrew
    linked=/nonexistent
    if [ -L "$configurations" ]; then
      linked=$(cd "$configurations" && pwd -P) || linked=/nonexistent
      rm "$configurations"
    fi
    mkdir -p "$configurations"
    chown "$owner" "$configurations"
    chmod go-w "$configurations"
    for file in "$configurations"/*.conf "$linked"/*.conf "$prefix"/etc/wireguard/*.conf; do
      target="$configurations/${file##*/}"
      if [ ! -f "$file" ]; then continue; fi
      if [ "$file" != "$target" ] && [ -e "$target" ]; then continue; fi
      if [ -n "$(find "$file" -type f -user "$owner" ! -perm +022)" ] && [ "$file" = "$target" ]; then continue; fi
      # a new file, as the existing one could still be open in another program
      copy=$(mktemp "$configurations/.import.XXXXXX")
      cat "$file" > "$copy"
      mv -f "$copy" "$target"
      if [ "$file" != "$target" ]; then rm -f "$file"; fi
    done

    """
}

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
