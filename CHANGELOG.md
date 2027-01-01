# Changelog

Versions follow [Semantic Versioning](https://semver.org).

## 1.4.1 - 2027-01-01

- No longer says *No preshared key* when another program like Rosenpass gives the key to the running tunnel, without adding it to the configuration
- Peerlight asks for your password once to update its helper, which now also checks the running tunnel for this. The key itself still never leaves the helper

## 1.4.0 - 2027-01-01

- The panel and *Manage tunnels…* show which peers have no preshared key, which protects recorded traffic against future quantum computers. The README explains how to add one
- Peerlight asks for your password once to update its helper, which now tells the app whether there is a key, but never the key itself
- Importing a file with a name that WireGuard doesn't allow, eg: longer than 15 characters, asks for another name instead of failing

## 1.3.0 - 2026-12-31

- Turn on tunnels by themselves depending on the Wi-Fi: some on networks you trust, others everywhere else. Choose this for each tunnel in *Manage tunnels…*
- One window to manage tunnels, trusted Wi-Fi and settings, instead of several menus. *Import*, *Settings* and *About* moved there, so the panel only has what you use every day
- *General* shows when Peerlight is built from source and from which commit, and the instructions to update match that

## 1.2.0 - 2026-12-31

### Security

Please update: in 1.0.0 and 1.1.0, a malicious program running under your account could become root without your password. The helper runs as root, but used the WireGuard tools and configurations in the folder of Homebrew, which any of your programs can change.

- The helper only runs its own copies of `wg`, `wg-quick`, `wireguard-go` and `bash`, which only root can change. Peerlight asks to update these when Homebrew has a new version
- Tunnels move to `/etc/wireguard`, and are only used if nobody but root can change them
- Only administrators and the user at the screen can use the helper
- Commands like `PostUp` need a complete path for programs of Homebrew or MacPorts, eg: `/opt/homebrew/bin/jq`
- The setting for another location of the WireGuard tools moved, see the README

### Added

- Peerlight tries to recover a tunnel that stops responding, also after sleep or a network change: it looks up the address of the server again and requests a new handshake
- Notification when that doesn't help, which you can mute for an hour or turn off in the settings
- Import all tunnels of the WireGuard app at once from the ZIP file it exports, with a single password prompt

### Changed

- No more overlap warnings for tunnels with `Table = off`, as these don't route anything
- The helper is updated, so macOS asks for your password after updating

## 1.1.0 - 2026-12-30

- Check for updates once a day, with a notification and a badge on the menu bar icon when a new version is ready. You can turn this off in the settings
- Warn before connecting a tunnel that routes the same networks as another one, and show overlaps in the details of a tunnel
- Reset the traffic totals of a tunnel with the button above its chart
- Peerlight now has the Apache 2.0 license
- Uninstalling no longer shows errors for parts that are already removed, and stops before removing anything without an administrator password

## 1.0.0 - 2026-12-30

First version of Peerlight.

- Connect multiple WireGuard tunnels at the same time
- Live RX/TX rates, totals and a chart of the last 60 seconds
- Status of each peer with the time since its last handshake, and a dot on the menu bar icon when one doesn't respond
- Import, edit and remove configurations, with syntax highlighting and live validation
- Settings to use the standard macOS colors, and to hide the peers of a tunnel
- Open at login (macOS 13 or later) and connect tunnels when the app launches
- Finds `wg-quick` installed by Homebrew or MacPorts
