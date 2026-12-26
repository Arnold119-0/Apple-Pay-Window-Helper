#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
dir="$(mktemp -d "$PWD/build.XXXXXX")"
app="$dir/Apple Pay Window Helper 2.3.0.app"
dest="$app/Contents"
mkdir -p "$dest/MacOS" "$dest/Resources" "$dir/WindowHelper.iconset"
swift=(/usr/bin/swiftc -warnings-as-errors -target arm64-apple-macosx26.0)
"${swift[@]}" Layout.swift LayoutCheck.swift -o "$dir/LayoutCheck"
"$dir/LayoutCheck"
"${swift[@]}" Events.swift Session.swift SessionCheck.swift -o "$dir/SessionCheck"
"$dir/SessionCheck"
sources=(App.swift Panel.swift Events.swift Stream.swift Session.swift Layout.swift Safari.swift)
# One Safari-only AX implementation. No background input or pet window writes.
[[ "$(grep -h 'AXUIElementSetAttributeValue' "${sources[@]}" | wc -l | tr -d ' ')" == 1 ]]
! grep -En 'AXUIElementPerformAction|CGEventPost|[Oo]sa[Ss]cript|AppleScript|kAXMinimizedAttribute as CFString,' "${sources[@]}" || exit 1
"${swift[@]}" -O "${sources[@]}" -o "$dest/MacOS/WindowHelper"
/usr/bin/swift Icon.swift "$dir/WindowHelper.iconset" "$dest/Resources/WindowHelper.icns"
cp Info.plist "$dest/Info.plist"
/usr/bin/plutil -lint "$dest/Info.plist"
/usr/bin/codesign --force --sign - --timestamp=none "$app"
/usr/bin/codesign --verify --strict --verbose "$app"
echo "$app"
