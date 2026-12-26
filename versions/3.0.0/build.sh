#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
dir="$(mktemp -d "$PWD/build.XXXXXX")"
app="$dir/Apple Pay Window Helper 3.0.0.app"
dest="$app/Contents"
mkdir -p "$dest/MacOS" "$dest/Resources" "$dir/WindowHelper.iconset"
swift=(/usr/bin/swiftc -O -warnings-as-errors -target arm64-apple-macosx26.0)
testSuite() {
    local name="$1"
    shift
    "${swift[@]}" "$@" "$name.swift" -o "$dir/$name"
    "$dir/$name"
}
core=(Events.swift Session.swift Safari.swift WindowShot.swift Layout.swift OverlayGeometry.swift PetMatcher.swift)
sources=(App.swift Operation.swift Panel.swift Stream.swift CaptureGate.swift VisionFlow.swift "${core[@]}")
[[ "$(grep -h 'AXUIElementSetAttributeValue' "${sources[@]}" | wc -l | tr -d ' ')" == 1 ]]
[[ "$(grep -h 'SCScreenshotManager.captureImage' "${sources[@]}" | wc -l | tr -d ' ')" == 1 ]]
! grep -En 'AXUIElementPerformAction|CGEventPost|[Oo]sa[Ss]cript|AppleScript|kAXMinimizedAttribute as CFString,|SCContentFilter\(display:|CGDisplayCreateImage|CGWindowListCreateImage|URLSession' "${sources[@]}" || exit 1
"${swift[@]}" "${sources[@]}" -o "$dest/MacOS/WindowHelper"
testSuite LayoutCheck Layout.swift
testSuite SessionCheck Events.swift Session.swift
testSuite CaptureGateCheck CaptureGate.swift
testSuite VisionFlowCheck CaptureGate.swift Events.swift VisionFlow.swift
testSuite OverlayGeometryCheck OverlayGeometry.swift
testSuite PetMatcherCheck PetMatcher.swift
testSuite ReferenceCheck CaptureGate.swift VisionFlow.swift "${core[@]}"
/usr/bin/swift Icon.swift "$dir/WindowHelper.iconset" "$dest/Resources/WindowHelper.icns"
cp Info.plist "$dest/Info.plist"
/usr/bin/plutil -lint "$dest/Info.plist"
/usr/bin/codesign --force --sign - --timestamp=none "$app"
/usr/bin/codesign --verify --strict --verbose "$app"
echo "$app"
