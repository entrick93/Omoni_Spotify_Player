#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Install Xcode Command Line Tools first: xcode-select --install"
  read -r -p "Press Return to close. "
  exit 1
fi
mkdir -p "Floatify.app/Contents/MacOS"
cp Info.plist "Floatify.app/Contents/Info.plist"
xcrun swiftc -target x86_64-apple-macosx12.0 -parse-as-library -O -framework SwiftUI -framework AppKit Floatify.swift -o "Floatify.app/Contents/MacOS/Floatify"
codesign --force --deep --sign - "Floatify.app"
echo "Built Floatify.app. Double-click it to launch."
read -r -p "Press Return to close. "
