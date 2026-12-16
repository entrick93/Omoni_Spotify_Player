OMONI MUSIC PLAYER — MENU BAR PLAYER FOR INTEL MAC / MACOS MONTEREY

1. Quit the previous Omoni using its music-note menu-bar icon, then open this Omoni Web.app. If macOS blocks it, Control-click it and choose Open.
2. Chrome opens for the first Spotify Premium sign-in. Click Connect Spotify and grant library access.
3. After sign-in, Omoni asks for macOS Accessibility permission so it can minimize ONLY its own Chrome window. Allow Omoni in System Preferences > Security & Privacy > Privacy > Accessibility. Then click Omoni's music-note icon and choose Hide Omoni Window. Your other Chrome windows remain visible.
4. Use the Previous, Play/Pause, and Next icons directly in the menu bar. Open the music-note menu to choose a playlist, saved album or liked song, and search. After searching, reopen the menu and choose Search Results. Selecting an artist loads its songs in Search Results.
5. Keep the minimized Omoni Chrome window and the menu-bar app open while listening. Show Omoni Window reopens its setup window. Quit Omoni ends the launcher; close its Chrome window too.

Omoni remembers the Spotify refresh token in your macOS Keychain. Sign Out removes it. New saved-library permissions may require signing out and reconnecting once. Spotify's developer-mode restrictions may limit which library data your app can access. The menu loads up to 50 items per library section.

Spotify's official Web Playback SDK needs Spotify Premium and Google Chrome. Your Spotify developer app must have the Web Playback SDK enabled and http://127.0.0.1:8888/callback configured as a redirect URI. The client secret is not included. Omoni serves its page only on 127.0.0.1:8888. The launcher is locally signed and not notarized.
