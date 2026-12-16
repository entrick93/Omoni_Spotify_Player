OMONI WEB — INTEL MAC / MACOS MONTEREY

1. Quit the older Omoni app if it is running.
2. Open Omoni Web.app. If macOS blocks it, Control-click it and choose Open.
3. Chrome opens Omoni in its own compact window without browser tabs or an address bar. Click Connect Spotify and sign in with Spotify Premium.
4. Select a playlist or search for a song or artist.

Omoni Web uses Spotify's official Web Playback SDK and plays through your browser. Your Spotify developer app must have the Web Playback SDK enabled, and its redirect URI must include http://127.0.0.1:8888/callback. You already configured this redirect for the earlier Omoni build. Developer-mode account restrictions may apply. Google Chrome must already be installed. Enable protected content if asked.

Keep Omoni Web running while using the browser player. Its music-note icon appears in the Mac menu bar; click it to reopen the player or quit. The player runs only on your Mac at 127.0.0.1:8888. Your API client secret is not included or required. Spotify account tokens are kept in the browser tab's session storage.

This is an experimental build and is not notarized. Playback requires a network connection and Spotify Premium. The Chrome app window does not automatically stay above other apps.
