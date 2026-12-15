# Floatify

A tiny, translucent, always-on-top player for the Spotify desktop app. Drag the background to move it. Use the controls to go back, play/pause, or skip; use × to quit. It follows you across spaces and can appear over full-screen windows.

## Build and run

Requires macOS 12 Monterey or later on an Intel Mac, Spotify for Mac, and Xcode or the free Xcode Command Line Tools.

1. Unzip this folder on your Mac.
2. Double-click `build.command`. If macOS blocks it, Control-click it and choose Open. If asked to install developer tools, run `xcode-select --install` in Terminal and run the build again after installation.
3. Double-click the resulting `Floatify.app`. If macOS blocks it, Control-click and choose Open.
4. Open Spotify, sign in, and start a song. When macOS asks, allow Floatify to control Spotify. If denied, enable it under System Settings → Privacy & Security → Automation.

Floatify controls the locally installed Spotify application using macOS automation. Spotify continues to play the audio and must remain open; Floatify is its small remote control. It does not use a Spotify API key or store your credentials. Pick music in Spotify itself. The progress bar is a display, not a seek control.

To rebuild after editing, run `build.command` again. The app is locally ad-hoc signed, not notarized or distributed through the App Store.
