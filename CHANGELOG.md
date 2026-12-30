# Changelog

Versions follow [Semantic Versioning](https://semver.org).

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
