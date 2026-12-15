# Floatify

Floatify is an experimental Spotify Premium player for Intel Macs running macOS Monterey 12 or newer. It bundles the open-source librespot playback engine; Spotify's desktop app is not required. Floatify is an independent project, not an official Spotify app.

## Before you start

- You need Spotify Premium, an internet connection, and access to your Spotify developer app. In the [Spotify Developer Dashboard](https://developer.spotify.com/dashboard), add exactly `http://127.0.0.1:8888/callback` to that app's Redirect URIs and save. The public client ID is already in the source. **Do not put the client secret in the app.** Spotify development-mode restrictions may require your Spotify account to be permitted in the app's user management settings.
- Apple's Xcode Command Line Tools are required. In Terminal, run `xcode-select --install` if they aren't installed.
- The Rust toolchain and Cargo are needed to build the bundled engine. Install Rust from https://rustup.rs/ and make sure `cargo --version` works in Terminal. The build downloads librespot 0.8.0 and its dependencies, which can take significant time and disk space. After building, Rust is not needed to run the app.

## Build and run

1. On your Mac, open this folder and double-click `build.command`. If macOS blocks it, Control-click it and choose Open. It builds both the playback engine and `Floatify.app` locally for Intel macOS 12. Building has not been tested on a Mac yet.
2. Open `Floatify.app` (Control-click → Open if needed). The playback engine should open a browser for Spotify sign-in. Allow it, then return to Floatify. Credentials for the engine are cached in `~/Library/Application Support/Floatify`.
3. Click **Connect Spotify** and approve the separate Spotify API sign-in in your browser. The refresh token is kept in your macOS Keychain. This uses the PKCE flow and no client secret. The two sign-ins serve different parts of the app.
4. Click **Library**, then select a playlist to start it on the Floatify device. Use previous, pause/play, and next in the main view. Drag the background to move the window. × quits Floatify and stops the playback engine.

The playback engine log is at `~/Library/Application Support/Floatify/librespot.log`. If the Floatify device is not found, make sure the playback sign-in completed and wait a few seconds. If sign-in fails, confirm the exact redirect URI and your Spotify developer app's access settings. To reset engine sign-in, quit the app and remove the cached credentials from that folder; to reset API sign-in, remove the `com.floatify.player.spotify` item from Keychain Access.

## Limitations

This is an experimental build. Librespot is an unofficial Spotify client and may break as Spotify changes. Its maintainers report that some newer Spotify accounts cannot obtain audio keys; Premium does not fix that issue and currently there is no known workaround. An `audio key error 0 1` in the log indicates this may affect your account. See https://github.com/librespot-org/librespot#readme.

This version lists the first 50 playlists. It does not yet support search, albums, artists, seeking, or volume adjustment. The small player is styled after the provided screenshot; the library is a compact view within the same window. Playback and account access must be tested with your own account. The app is locally signed, not notarized or distributed through the App Store.
