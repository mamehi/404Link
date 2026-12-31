#!/bin/sh
# Builds 404Link.app next to this script:  sh mac/build.sh   (needs Xcode or its command line tools)
set -eu
here="$(cd "$(dirname "$0")" && pwd)"; app="$here/build/404Link.app"; plist="$app/Contents/Info.plist"
mkdir -p "$app/Contents/MacOS"
swiftc -O -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macosx14.0" -o "$app/Contents/MacOS/404Link" "$here"/*.swift
"$app/Contents/MacOS/404Link" --check
printf '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict/></plist>' > "$plist"
for pair in CFBundleName=404Link CFBundleIdentifier=io.github.mamehi.404link CFBundleExecutable=404Link CFBundlePackageType=APPL \
    CFBundleShortVersionString=0.1 LSMinimumSystemVersion=14.0 \
    NSLocalNetworkUsageDescription="Finds your hub in this network and tells it which song plays."; do
    plutil -insert "${pair%%=*}" -string "${pair#*=}" "$plist"
done
plutil -insert LSUIElement -bool YES "$plist"
plutil -insert NSBonjourServices -json '["_osc._udp"]' "$plist"
if [ -d "$here/AppIcon.icon" ]; then # made with Icon Composer
    mkdir -p "$app/Contents/Resources"
    xcrun actool "$here/AppIcon.icon" --compile "$app/Contents/Resources" --app-icon AppIcon --platform macosx --minimum-deployment-target 14.0 \
        --output-partial-info-plist "$here/build/icon.plist" > /dev/null
    for key in CFBundleIconFile CFBundleIconName; do plutil -insert $key -string AppIcon "$plist"; done
fi
codesign --force --sign - "$app"
echo "$app"
