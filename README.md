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

<table>
<tr>
<td width="50%" valign="top">
<img src="docs/tunnels.png" alt="Three tunnels in the panel, two of them are connected">
<br><b>⚡️ Multiple tunnels</b><br>Connect and disconnect each one independently.
</td>
<td width="50%" valign="top">
<img src="docs/traffic.png" alt="Rates, totals and a chart of the traffic of a tunnel">
<br><b>📈 Live traffic</b><br>RX/TX rates, a chart of the last 60 seconds and totals that you can reset, per tunnel.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<img src="docs/health.png" alt="A peer without a handshake for 6 minutes, with buttons to try again and to edit it">
<br><b>🩺 Connection health</b><br>See exactly which endpoint stopped responding, with a dot on the menu bar icon and a notification.
</td>
<td width="50%" valign="top">
<img src="docs/recovery.png" alt="The same tunnel twice, first with a peer that is not responding and then connected">
<br><b>🔁 Recovers by itself</b><br>Finds servers again that changed their address, also after sleep or on another network.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<img src="docs/overlap.png" alt="A warning that another tunnel has the same network, and that only one gets the traffic">
<br><b>🔀 Overlap warning</b><br>Know when two tunnels route the same network, before you connect.
</td>
<td width="50%" valign="top">
<img src="docs/editor.png" alt="A configuration with two mistakes underlined, and an explanation of both">
<br><b>✏️ Built-in editor</b><br>Syntax highlighting and validation while you type.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<img src="docs/import.png" alt="A warning that a configuration contains commands that run as root">
<br><b>📥 Import & remove</b><br>Add <code>.conf</code> files or the ZIP file exported by the WireGuard app, with a warning if they contain commands.
</td>
<td width="50%" valign="top">
<img src="docs/colors.png" alt="The panel with the colors of Peerlight, and with those of macOS">
<br><b>🎨 Your look</b><br>Use the standard macOS colors or hide the peers, in the settings.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<img src="docs/settings.png" alt="The settings, like opening Peerlight at login">
<br><b>🚀 Ready when you are</b><br>Open at login, and pick the tunnels that connect at launch.
</td>
<td width="50%" valign="top">
<img src="docs/updates.png" alt="The panel with a highlighted command to update">
<br><b>⬆️ Easy to update</b><br>Tells you when there is a new version, and never installs anything by itself.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<img src="docs/wifi.png" alt="Two trusted networks, Home is connected">
<br><b>📶 The right tunnels everywhere</b><br>Turn on some tunnels at home and others on Wi-Fi you don't trust, all by itself.
</td>
<td width="50%" valign="top">
<img src="docs/manage.png" alt="A window with the tunnels on the left, and the details of the selected one on the right">
<br><b>🗂 One window for the rest</b><br>Manage tunnels, trusted Wi-Fi and settings in one place, so the menu bar stays simple.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<img src="docs/preshared-key.png" alt="Two peers of a tunnel, the second one has no preshared key">
<br><b>🔑 Preshared key check</b><br>See which peers have no <a href="#preshared-keys">extra key against future quantum computers</a>.
</td>
<td width="50%" valign="top">
<img src="docs/import-name.png" alt="A dialog to choose a shorter name for an imported tunnel">
<br><b>🏷 Any file name</b><br>Import files with a name that is too long for WireGuard, Peerlight suggests a shorter one.
</td>
</tr>
</table>

🔒 **Careful with root**: macOS asks for your approval before a configuration is opened or changed, and the part that runs as root only uses files that nobody else can change.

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
2. Click the menu bar icon and choose *Manage tunnels…*, then *Import…* to add `.conf` files, or all your tunnels at once from the WireGuard app: use *Export Tunnels to Zip…* there and import that file. Tunnels that are already in `/etc/wireguard` show up by themselves. Those in the `etc/wireguard` folder of Homebrew are moved there, because other programs could change them where they were.
3. Turn on the switch next to the tunnel. Click its name to see the traffic and peers.

### Change tunnels with the Wi-Fi

In *Manage tunnels…*, choose for each tunnel when to turn it on: on trusted Wi-Fi, or on other Wi-Fi. Turn on the network you are on under *Trusted Wi-Fi* in the same window.

Tunnels only change when the network does, so what you turn on or off yourself stays that way until then. Nothing changes without Wi-Fi. Networks without a password are never trusted, because anyone can give a network the name of yours. Don't trust networks with a password that strangers know, like in a hotel.

macOS asks if Peerlight can use your location, as it doesn't tell apps the name of the Wi-Fi without that. Peerlight doesn't use the location itself, and the names of your networks stay on your Mac.

### Preshared keys

WireGuard's key exchange isn't post-quantum by default: someone could record your traffic today, and decrypt it once there are quantum computers that can break it. A preshared key is a second secret that protects against this. It is optional and different for each peer. Click a connected tunnel in the panel to see which peers don't have one, or select any tunnel in *Manage tunnels…*. They work fine without.

To add one yourself:

1. Create a key with `wg genpsk`.
2. Add `PresharedKey = …` with this key to the `[Peer]` section of the server on your Mac (*Manage tunnels…*, then *Edit…*), and to the `[Peer]` section of your Mac on the server.
3. Connect the tunnel again on both sides.

- **Both sides need the same key**, or the tunnel stops working. Make sure that you can still reach the server without the tunnel.
- **Share the key safely**. It doesn't help if someone can record or read it on the way, so don't send it by mail or chat. OpenSSH 9.0 and later use a post-quantum key exchange by default.
- **You don't manage the server?** Ask whoever does, some VPN providers already include a preshared key in their configurations.

[Rosenpass](https://rosenpass.eu) can do this for you, and replaces the key every couple of minutes. It has to run on both sides. Its keys are not in the configuration, so Peerlight only sees them while the tunnel is connected.

Peerlight only knows whether there is a key. It can't tell how that key was shared, so it never says that a tunnel is quantum-safe.

### Update or uninstall

```sh
brew update && brew upgrade peerlight && peerlight   # update
peerlight uninstall && brew uninstall peerlight      # remove the app, its helper and its settings
```

Uninstalling keeps your tunnel configurations.

Peerlight asks GitHub once a day if there is a new version, and tells you how to update. It never installs anything by itself and sends nothing about you or your tunnels, though GitHub does see your IP address, like with any website. You can turn this off in the settings.

<details>
<summary><b>wg-quick is not found</b></summary>

Peerlight looks for Homebrew (`/opt/homebrew`, `/usr/local`) and MacPorts (`/opt/local`). For another location, set it and open Peerlight again:

```sh
sudo defaults write /Library/Preferences/io.github.b-mx.peerlight.helper prefix /path/to/prefix
```

</details>

<details>
<summary><b>How it works, and why it is safe</b></summary>

- The **app** handles the interface. It reads traffic counters from the kernel, which needs no privileges.
- A small **helper** runs as root to connect tunnels using `wg-quick`. macOS has no smaller permission for this: creating the interface, routes and addresses all need root. It also reads the time of handshakes using `wg`, and has it look up the endpoints in your configuration again when a peer stops responding. It only passes addresses, endpoints, statistics and whether a peer has a preshared key to the app, never the keys themselves.
- **Recovery has a limit**: a tunnel that routes all traffic or sets its own DNS usually can't look up a new address while it is down. Turn it off and on again in that case. Peerlight doesn't do this by itself, because your traffic would go outside of the tunnel in the meantime.
- The helper **can't change configurations**. Any of your programs can ask it to connect a tunnel, and `wg-quick` runs commands like `PostUp` as root, so that would let any program become root. Importing, editing and removing go through the administrator prompt of macOS instead.
- The helper **only uses files that belong to root**. Your programs can change what is in the folder of Homebrew, so the helper has its own copies of the WireGuard tools in `/Library/PrivilegedHelperTools`, and only uses tunnels in `/etc/wireguard`. After Homebrew updates the tools, Peerlight asks if it should copy them again.
- **Check your own scripts**: when `PostUp` or a similar command runs a script, make sure that only root can change that script.

</details>

<details>
<summary><b>Development</b></summary>

```sh
just test         # run the unit tests
just run          # build and open without installing
just screenshots  # create the images of this page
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
