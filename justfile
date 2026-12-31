# Only the Xcode command line tools are needed: xcode-select --install

set shell := ["bash", "-euo", "pipefail", "-c"]

app := "build/Peerlight.app"
installed := "/Applications/Peerlight.app"
label := "io.github.b-mx.peerlight.helper"
plist := "Resources/Info.plist"
version := `/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist`

# list recipes
default:
    @just --list

# build build/Peerlight.app
[parallel]
build: _build-app _build-helper && _bundle

_build-app: (_compile "Peerlight" "-O" "Sources/Shared/*.swift Sources/App/*.swift")

_build-helper: (_compile label "-O" "Sources/Shared/*.swift Sources/Helper/*.swift")

# compile sources to build/NAME
_compile name flags sources:
    mkdir -p build
    swiftc -swift-version 5 -target "$(uname -m)-apple-macosx11.0" {{ flags }} -module-name "{{ replace_regex(name, '[^a-zA-Z0-9]', '_') }}" {{ sources }} -o "build/{{ name }}"

# the signature is a local one, that is not trusted by other computers
_bundle:
    rm -rf {{ app }}
    mkdir -p {{ app }}/Contents/{MacOS,Helpers,Resources}
    cp {{ plist }} {{ app }}/Contents/
    # releases don't have a repository, so this tells which commit it is built from
    if [ -e .git ]; then plutil -insert PeerlightCommit -string "$(git describe --always --exclude '*' --dirty=', with changes')" {{ app }}/Contents/Info.plist; fi
    cp Resources/AppIcon.icns Resources/*.pdf LICENSE NOTICE {{ app }}/Contents/Resources/
    cp build/Peerlight {{ app }}/Contents/MacOS/
    cp build/{{ label }} {{ app }}/Contents/Helpers/
    codesign --force --options runtime --sign - --identifier {{ label }} {{ app }}/Contents/Helpers/{{ label }}
    # to see the name of the Wi-Fi
    codesign --force --options runtime --entitlements Resources/Peerlight.entitlements --sign - {{ app }}

# run the unit tests
test: (_compile "tests" "" "$(ls Sources/*/*.swift | grep -v /main.swift) Tests/main.swift")
    build/tests

# create the images of the README, look at each of them before committing
screenshots: (_compile "screenshots" "" "$(ls Sources/{Shared,App}/*.swift | grep -v /main.swift) scripts/screenshots/main.swift")
    build/screenshots

# build and open without installing
run: build
    open {{ app }}

# build and install to /Applications
install: build
    osascript -e 'quit app "Peerlight"' || true
    rm -rf {{ installed }}
    cp -R {{ app }} {{ installed }}
    open {{ installed }}

# remove the app and its helper, tunnel configurations are kept
uninstall:
    @scripts/uninstall.sh

# check if everything needed to build and run is present and working
doctor:
    @scripts/doctor.sh {{ label }} {{ installed }}

# show how often Peerlight is installed and downloaded
stats:
    @scripts/stats.sh

# create a disk image for distribution
dist: build
    rm -rf build/dist && mkdir -p build/dist
    cp -R {{ app }} build/dist/
    ln -s /Applications build/dist/Applications
    hdiutil create -quiet -ov -volname Peerlight -srcfolder build/dist build/Peerlight-{{ version }}.dmg

# increase the version (semver): just bump major|minor|patch
bump part="patch":
    #!/usr/bin/env bash
    set -euo pipefail
    IFS=. read -r major minor patch <<< "{{ version }}"
    case "{{ part }}" in
        major) new="$((major + 1)).0.0" ;;
        minor) new="$major.$((minor + 1)).0" ;;
        patch) new="$major.$minor.$((patch + 1))" ;;
        *) echo "Use major, minor or patch" >&2; exit 1 ;;
    esac
    /usr/libexec/PlistBuddy -c "Set CFBundleShortVersionString $new" -c "Set CFBundleVersion $new" {{ plist }}
    echo "{{ version }} -> $new"

# remove everything that was built
clean:
    rm -rf build
