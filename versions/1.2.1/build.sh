#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
dir="$(mktemp -d "$PWD/build.XXXXXX")"
dest="$dir/Apple Pay Window Helper 1.2.1.app/Contents"
# Fail if an additional AX write is introduced. Only AXMinimized may be set.
writes="$(grep -h 'AXUIElementSetAttributeValue' PetWindow.swift WindowHelper.swift Controls.swift Engine.swift)"
[[ "$(printf '%s\n' "$writes" | wc -l | tr -d ' ')" == "1" && "$writes" == *"AXUIElementSetAttributeValue(w,kAXMinimizedAttribute as CFString,"* ]] || exit 1
/usr/bin/swiftc Engine.swift PetWindow.swift GeometryCheck.swift -o "$dir/GeometryCheck"
"$dir/GeometryCheck"
mkdir -p "$dest/MacOS" "$dest/Resources" "$dir/WindowHelper.iconset"
/usr/bin/swiftc Engine.swift Check.swift -o "$dir/Check"
"$dir/Check"
/usr/bin/swiftc -O -target arm64-apple-macosx26.0 Engine.swift PetWindow.swift Controls.swift WindowHelper.swift -o "$dest/MacOS/WindowHelper"
/usr/bin/swift Icon.swift "$dir/WindowHelper.iconset" "$dest/Resources/WindowHelper.icns"
cp Info.plist "$dest/Info.plist"
/usr/bin/plutil -lint "$dest/Info.plist"
/usr/bin/codesign --force --sign - --timestamp=none "$dir/Apple Pay Window Helper 1.2.1.app"
/usr/bin/codesign --verify --strict --verbose "$dir/Apple Pay Window Helper 1.2.1.app"
echo "$dir/Apple Pay Window Helper 1.2.1.app"
