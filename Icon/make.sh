#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/AppIcon.iconset"
swiftc icon.swift -o "$work/icon"
"$work/icon" "$work/AppIcon.iconset"
iconutil -c icns "$work/AppIcon.iconset" -o AppIcon.icns
