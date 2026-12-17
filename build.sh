#!/bin/zsh
set -eu
cd "${0:A:h}"
swift build -c release
app="$HOME/Applications/LocalType.app"
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/"
cp .build/release/LocalType "$app/Contents/MacOS/"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
