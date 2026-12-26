#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
dir="$(mktemp -d "$PWD/build.XXXXXX")"
app="$dir/Apple Pay Window Helper 3.1.app"
dest="$app/Contents"
mkdir -p "$dest/MacOS" "$dest/Resources" "$dir/WindowHelper.iconset"
swift=(/usr/bin/swiftc -O -warnings-as-errors -target arm64-apple-macosx26.0)
testSuite() {
    local name="$1"
    shift
    "${swift[@]}" "$@" "$name.swift" -o "$dir/$name"
    "$dir/$name"
}
core=(Events.swift Journey.swift Corner.swift Session.swift Pair.swift)
sources=(App.swift Panel.swift Stream.swift Safari.swift DotWindow.swift PanelMatch.swift WindowShot.swift OverlayGeometry.swift PetMatcher.swift "${core[@]}")
[[ "$(grep -h 'AXUIElementSetAttributeValue' "${sources[@]}" | wc -l | tr -d ' ')" == 2 ]]
grep -q 'AXUIElementSetAttributeValue(w,kAXPositionAttribute as CFString,value)' DotWindow.swift
[[ "$(grep -h 'SCScreenshotManager.captureImage' "${sources[@]}" | wc -l | tr -d ' ')" == 1 ]]
! grep -En 'AXUIElementPerformAction|CGEventPost|[Oo]sa[Ss]cript|AppleScript|SCContentFilter\(display:|CGDisplayCreateImage|CGWindowListCreateImage|URLSession|kAXValueAttribute|CGRequestScreenCaptureAccess|AXUIElementCreateSystemWide' "${sources[@]}" || exit 1
! grep -En 'kAXChildrenAttribute|kAXValueAttribute|kAXTitleAttribute' DotWindow.swift PanelMatch.swift || exit 1
testSuite PanelMatchCheck Corner.swift PanelMatch.swift
testSuite SessionCheck Events.swift Session.swift Corner.swift
testSuite CornerCheck "${core[@]}"
testSuite OverlayGeometryCheck OverlayGeometry.swift
testSuite PetMatcherCheck PetMatcher.swift
"${swift[@]}" "${sources[@]}" -o "$dest/MacOS/WindowHelper"
/usr/bin/swift Icon.swift "$dir/WindowHelper.iconset" "$dest/Resources/WindowHelper.icns"
cp Info.plist "$dest/Info.plist"
/usr/bin/plutil -lint "$dest/Info.plist"
/usr/bin/codesign --force --sign - --timestamp=none "$app"
/usr/bin/codesign --verify --strict --verbose "$app"
echo "$app"
