#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export PATH="$HOME/.cargo/bin:$PATH"
trap 'echo; echo "Build stopped. See the message above."; read -r -p "Press Return to close. "' ERR
if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Install Xcode Command Line Tools first: xcode-select --install"
  exit 1
fi
if ! command -v cargo >/dev/null 2>&1; then
  echo "Rust and Cargo are required to build the bundled playback engine. See README.md."
  exit 1
fi
mkdir -p "Floatify.app/Contents/MacOS" "Floatify.app/Contents/Resources" build
cp Info.plist "Floatify.app/Contents/Info.plist"
echo "Building the Spotify playback engine. This may take several minutes..."
cargo install librespot --version 0.8.0 --locked --root "$PWD/build" --force
cp build/bin/librespot "Floatify.app/Contents/Resources/librespot"
echo "Building Floatify..."
xcrun swiftc -target x86_64-apple-macosx12.0 -parse-as-library -O -framework SwiftUI -framework AppKit -framework Network -framework Security -framework CryptoKit Floatify.swift -o "Floatify.app/Contents/MacOS/Floatify"
codesign --force --deep --sign - "Floatify.app"
echo "Built Floatify.app. Open it from this folder."
read -r -p "Press Return to close. "
