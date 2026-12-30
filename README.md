<div align="center">

<img src="docs/icon.png" width="160" alt="Peerlight icon">

# Peerlight

**All your WireGuard tunnels, one click away in the macOS menu bar.**

![macOS 11+](https://img.shields.io/badge/macOS-11%2B-000?logo=apple)
![Swift](https://img.shields.io/badge/Swift-AppKit%20%2B%20SwiftUI-F05138?logo=swift&logoColor=white)
[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-257DE0)](LICENSE)

<img src="docs/menu.png" width="760" alt="The panel in light and dark mode, showing the traffic of a tunnel and the status of its two peers">

</div>

## Why

The official WireGuard app connects one tunnel at a time. Peerlight drives `wg-quick`, so you can run as many as you like and see what each of them is doing.

## Features

| | |
|---|---|
| ⚡️ **Multiple tunnels** | Connect and disconnect each one independently |
| 📈 **Live traffic** | RX/TX rates, totals that you can reset and a chart of the last 60 seconds per tunnel |
| 🔀 **Overlap warning** | Know when two tunnels route the same network, before you connect |
| 🩺 **Connection health** | See exactly which endpoint stopped responding, with a dot on the menu bar icon |
| ✏️ **Built-in editor** | Syntax highlighting and validation while you type |
| 📥 **Import & remove** | Add `.conf` files, with a warning if they contain commands |
| 🎨 **Your look** | Use the standard macOS colors or hide the peers, in the settings |
| 🚀 **Ready when you are** | Open at login, and pick the tunnels that connect at launch |
| 🔒 **Careful with root** | macOS asks for your approval before a configuration is opened or changed |

<img src="docs/editor.png" alt="The configuration editor, without and with errors">

## Get started

Peerlight runs on **macOS 11 Big Sur or later**. Opening it at login from the settings needs macOS 13 Ventura or later. It is developed and tested on macOS 27.

### Install

You need [Homebrew](https://brew.sh) and the Xcode command line tools (`xcode-select --install`), not Xcode itself.

```sh
brew install b-mx/tap/peerlight
peerlight
```

Homebrew builds Peerlight on your Mac. The second command copies it to `/Applications` and opens it.

<details>
<summary><b>Install from source instead</b></summary>

```sh
brew install wireguard-tools just
git clone https://github.com/b-mx/peerlight.git
cd peerlight
just install
```

In this folder, `just doctor` tells you what is missing if something doesn't work. Update with `git pull && just install`, and uninstall with `just uninstall`.

</details>

### First tunnel

1. When Peerlight asks to install its helper, approve it with an administrator password. The helper is what connects your tunnels.
2. Click the menu bar icon and choose *Import configuration…* to add a `.conf` file. Tunnels that are already in `/etc/wireguard` or in the `etc/wireguard` folder of Homebrew show up by themselves.
3. Turn on the switch next to the tunnel. Click its name to see the traffic and peers.

### Update or uninstall

```sh
brew update && brew upgrade peerlight && peerlight   # update
peerlight uninstall && brew uninstall peerlight      # remove the app, its helper and its settings
```

Uninstalling keeps your tunnel configurations.

Peerlight asks GitHub once a day if there is a new version, and tells you how to update. It never installs anything by itself and sends nothing about you or your tunnels, though GitHub does see your IP address, like with any website. You can turn this off in the settings.

<details>
<summary><b>wg-quick is not found</b></summary>

Peerlight looks for Homebrew (`/opt/homebrew`, `/usr/local`) and MacPorts (`/opt/local`). For another location, set it and restart your Mac:

```sh
sudo defaults write io.github.b-mx.peerlight.helper prefix /path/to/prefix
```

</details>

<details>
<summary><b>How it works, and why it is safe</b></summary>

- The **app** handles the interface. It reads traffic counters from the kernel, which needs no privileges.
- A small **helper** runs as root to connect tunnels using `wg-quick`. It also reads the time of handshakes using `wg`. It only passes addresses, endpoints and statistics to the app, never keys.
- The helper **can't change configurations**. It accepts requests from any local process and `wg-quick` runs commands like `PostUp` as root, so that would let any process become root. Importing, editing and removing go through the administrator prompt of macOS instead.

</details>

<details>
<summary><b>Development</b></summary>

```sh
just test         # run the unit tests
just run          # build and open without installing
just doctor       # check if everything is present and working
just dist         # create a disk image
just bump minor   # new version: major, minor or patch
just clean        # remove everything that was built
```

Versions follow [Semantic Versioning](https://semver.org), changes are listed in the [changelog](CHANGELOG.md).

</details>

## Roadmap

- [x] **Homebrew package**: install and update with `brew`, without cloning this repository
- [x] **Check for updates**: a notification when a new version is ready, which you can turn off in the settings

## Security

Please report vulnerabilities [privately](SECURITY.md).

## License

[Apache-2.0](LICENSE). WireGuard is a registered trademark of Jason A. Donenfeld, this project is not affiliated with it.

## Thanks

Peerlight is inspired by [macos-menubar-wireguard](https://github.com/aequitas/macos-menubar-wireguard), © 2018 [Johan Bloemberg](https://github.com/aequitas) and contributors. It started in December 2026 as a modified version of that app, and nearly all of the code has been rewritten since.
Thank you Johan and Evgeniy, for the inspiration!
