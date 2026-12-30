#!/bin/sh
# Remove Peerlight and its helper. Tunnel configurations are kept. Safe to run again.
set -e
label=io.github.b-mx.peerlight.helper

echo "Removing the helper needs your administrator password."
sudo -v
if pgrep -xq Peerlight; then osascript -e 'quit app "Peerlight"' || true; fi
if launchctl print "system/$label" >/dev/null 2>&1; then sudo launchctl bootout "system/$label" || true; fi
sudo rm -f "/Library/LaunchDaemons/$label.plist" "/Library/PrivilegedHelperTools/$label"
sudo rm -rf /Library/PrivilegedHelperTools/io.github.b-mx.peerlight.tools
# settings only exist when something was changed
sudo defaults delete "/Library/Preferences/$label" 2>/dev/null || true
defaults delete io.github.b-mx.peerlight 2>/dev/null || true
rm -rf /Applications/Peerlight.app
echo "Peerlight is removed, your tunnel configurations in /etc/wireguard are kept."
