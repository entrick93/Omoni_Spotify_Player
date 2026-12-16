OMONI MUSIC PLAYER — MENU BAR PLAYER FOR INTEL MAC / MACOS MONTEREY

1. Quit the previous Omoni using its menu-bar icon and close its Omoni player window in Chrome. Unzip this update and replace the previous Omoni Web.app.
2. Open Omoni Web.app. If macOS blocks it, Control-click it and choose Open.
3. Omoni starts its own separate Chrome process and profile. On the first launch, sign in to Spotify Premium in the Omoni window and allow the requested library access. Its own Chrome window is hidden after the player connects. Your regular Chrome windows are not part of Omoni's profile.
4. Use the music-note menu in the Mac menu bar to browse playlists, saved albums, liked songs and search. Use the previous, play/pause and next icons beside it. After a menu-bar search, reopen the menu and choose Search Results.
5. Show Player Window opens Omoni's native controls. Its red close button hides that window while playback continues. Show Spotify Sign-in opens the separate Chrome window when you need to sign in. Quit Omoni stops the player and closes its dedicated Chrome process.

Omoni remembers the Spotify refresh token in your macOS Keychain and keeps Chrome cookies in its own profile. It does not store your Spotify password itself. Sign Out removes the Omoni refresh token. Your Mac may ask once to allow the updated app to access its existing Keychain entry. Spotify can still require you to sign in again if the saved session expires or is revoked.

Google Chrome and Spotify Premium are required. The browser process remains running in the background while Omoni plays. Your Spotify developer app must have Web Playback SDK enabled and http://127.0.0.1:8888/callback configured as a redirect URI. Your client secret is not included. The launcher is locally signed and not notarized. Spotify's developer-mode limits may affect library access.
