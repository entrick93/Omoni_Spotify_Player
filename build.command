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
mkdir -p "Omoni.app/Contents/MacOS" "Omoni.app/Contents/Resources" build
cp Info.plist "Omoni.app/Contents/Info.plist"
echo "Building the Spotify playback engine. This may take several minutes..."
cargo install librespot --version 0.8.0 --locked --root "$PWD/build" --force
cp build/bin/librespot "Omoni.app/Contents/Resources/librespot"
echo "Building Omoni..."
xcrun swiftc -target x86_64-apple-macosx12.0 -parse-as-library -O -framework SwiftUI -framework AppKit -framework Network -framework Security -framework CryptoKit Omoni.swift -o "Omoni.app/Contents/MacOS/Omoni"
codesign --force --deep --sign - "Omoni.app"
echo "Built Omoni.app. Open it from this folder."
read -r -p "Press Return to close. "
