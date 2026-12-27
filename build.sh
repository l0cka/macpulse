#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release --product MacPulse
app=build/MacPulse.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/MacPulse "$app/Contents/MacOS/MacPulse"
cp Info.plist "$app/Contents/Info.plist"
cp Icon/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$app"
touch "$app"
echo "Built $PWD/$app"
