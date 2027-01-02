#!/bin/sh
# Builds 404Link.app next to this script:  sh mac/build.sh   (needs Xcode or its command line tools)
set -eu
here="$(cd "$(dirname "$0")" && pwd)"; app="$here/build/404Link.app"; plist="$app/Contents/Info.plist"
mkdir -p "$app/Contents/MacOS"
swiftc -O -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macosx14.0" -o "$app/Contents/MacOS/404Link" "$here"/*.swift
"$app/Contents/MacOS/404Link" --check

vendor="$here/mediaremote-adapter"; framework="$app/Contents/Frameworks/MediaRemoteAdapter.framework"; in="$framework/Versions/A"
mkdir -p "$in/Resources" "$app/Contents/Resources"
clang -dynamiclib -fobjc-arc -fvisibility=default -O2 -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 -I"$vendor/include" -I"$vendor/src" \
    -framework Foundation -framework AppKit -framework UniformTypeIdentifiers -o "$in/MediaRemoteAdapter" "$vendor"/src/adapter/*.m "$vendor"/src/private/*.m "$vendor"/src/utility/*.m
ln -sfn A "$framework/Versions/Current"
for name in MediaRemoteAdapter Resources; do ln -sfn "Versions/Current/$name" "$framework/$name"; done
printf '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>com.vandenbe.MediaRemoteAdapter</string><key>CFBundleExecutable</key><string>MediaRemoteAdapter</string><key>CFBundlePackageType</key><string>FMWK</string></dict></plist>' > "$in/Resources/Info.plist"
cp "$vendor/bin/mediaremote-adapter.pl" "$app/Contents/Resources/"
cp "$here/../images/logo.svg" "$here/../images/mark.svg" "$app/Contents/Resources/"
cp "$here"/../fonts/*.ttf "$here"/../licenses/*.txt "$app/Contents/Resources/"
cp "$here/../LICENSE" "$app/Contents/Resources/404Link-GPL-3.0.txt"
cp "$vendor/LICENSE" "$app/Contents/Resources/mediaremote-adapter-LICENSE.txt"
codesign --force --sign - "$framework"

printf '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict/></plist>' > "$plist"
for pair in CFBundleName=404Link CFBundleIdentifier=io.github.mamehi.404link CFBundleExecutable=404Link CFBundlePackageType=APPL \
    CFBundleShortVersionString=0.1 ATSApplicationFontsPath=. LSMinimumSystemVersion=14.0 \
    NSLocalNetworkUsageDescription="Finds your hub in this network and tells it which song plays." \
    NSAudioCaptureUsageDescription="Hears the beat, so that the lyrics on your hub move with it. Nothing is recorded."; do
    plutil -insert "${pair%%=*}" -string "${pair#*=}" "$plist"
done
plutil -insert LSUIElement -bool YES "$plist"
plutil -insert NSAppTransportSecurity -json '{"NSAllowsLocalNetworking": true}' "$plist"
plutil -insert CFBundleLocalizations -json '["en", "ko"]' "$plist"
plutil -insert NSBonjourServices -json '["_osc._udp"]' "$plist"
if [ -d "$here/AppIcon.icon" ]; then # made with Icon Composer
    mkdir -p "$app/Contents/Resources"
    xcrun actool "$here/AppIcon.icon" --compile "$app/Contents/Resources" --app-icon AppIcon --platform macosx --minimum-deployment-target 14.0 \
        --output-partial-info-plist "$here/build/icon.plist" > /dev/null
    for key in CFBundleIconFile CFBundleIconName; do plutil -insert $key -string AppIcon "$plist"; done
fi
codesign --force --sign - "$app"
echo "$app"
