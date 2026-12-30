#!/bin/bash
# Check if everything needed to build and run Peerlight is present. Doesn't change anything.
# Usage: doctor.sh HELPER_LABEL INSTALLED_APP
label=$1
app=$2
failed=0

ok() { echo "✓ $1"; }
# problem and how to solve it
problem() { echo "✗ $1"; echo "  → $2"; failed=1; }

echo "Build"
if xcrun --find swiftc >/dev/null 2>&1; then ok "Swift compiler"
else problem "Swift compiler not found" "xcode-select --install"; fi

echo "WireGuard"
prefix=$(for path in /opt/homebrew /usr/local /opt/local; do [ -x "$path/bin/wg-quick" ] && echo "$path" && break; done)
if [ -z "$prefix" ]; then
    problem "wg-quick not found" "brew install wireguard-tools"
else
    ok "wg-quick in $prefix"
    if [ -x "$prefix/bin/wg" ]; then ok "wg"; else problem "wg not found" "brew reinstall wireguard-tools"; fi
    if [ -x "$prefix/bin/wireguard-go" ]; then ok "wireguard-go"
    else problem "wireguard-go not found" "brew install wireguard-go"; fi
    # wg-quick needs a newer version than the one included in macOS
    if [ -x "$prefix/bin/bash" ] && "$prefix/bin/bash" -c '((BASH_VERSINFO[0] >= 4))'; then ok "bash 4 or later"
    else problem "bash 4 or later not found" "brew install bash"; fi
    count=$(ls /etc/wireguard/*.conf 2>/dev/null | wc -l | tr -d ' ')
    ok "$count tunnel configurations"
    if ls "$prefix"/etc/wireguard/*.conf >/dev/null 2>&1; then
        problem "Configurations in $prefix/etc/wireguard are not used" "Open Peerlight to move them"
    fi
fi

echo "Peerlight"
helper="/Library/PrivilegedHelperTools/$label"
if [ ! -d "$app" ]; then
    problem "Not installed in $app" "just install"
else
    ok "Version $(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")"
    if codesign --verify --deep --strict "$app" 2>/dev/null; then ok "Signature is intact"
    else problem "Signature is broken" "just install"; fi
fi
if [ ! -x "$helper" ]; then
    problem "Helper is not installed" "Open Peerlight and choose Install Helper"
else
    ok "Helper is installed"
    # only the owner should be able to change something that runs as root
    if [ "$(stat -f '%Su %Lp' "$helper")" = "root 755" ]; then ok "Helper is protected"
    else problem "Helper has wrong permissions" "just uninstall, and install again"; fi
    tools=/Library/PrivilegedHelperTools/io.github.b-mx.peerlight.tools
    if [ ! -x "$tools/bin/wg-quick" ]; then problem "Helper has no WireGuard tools" "Open Peerlight again"
    elif [ -z "$(find "$tools" ! -user root -o -perm +022)" ]; then ok "WireGuard tools of the helper are protected"
    else problem "WireGuard tools of the helper have wrong permissions" "just uninstall, and install again"; fi
    if launchctl print "system/$label" >/dev/null 2>&1; then ok "Helper is available"
    else problem "Helper is not loaded" "Allow Peerlight in System Settings > General > Login Items & Extensions"; fi
    if [ -d "$app" ] && ! cmp -s "$helper" "$app/Contents/Helpers/$label"; then
        echo "- Helper is from another build, this is fine unless its version changed"
    fi
fi
exit $failed
