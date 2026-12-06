# Cross-Platform `music_kit` (Vendored & Extended)

Originally vendored from https://github.com/misiio/flutter_music_kit @ `0dcab8f` (MIT, see `LICENSE`), and extended for full cross-platform Apple Music support:

| Platform | Implementation | Notes |
| --- | --- | --- |
| **iOS** | Native MusicKit (`darwin/`) | `ApplicationMusicPlayer`, supports system-managed offline playback. |
| **macOS 14+** | Native MusicKit (`darwin/`) | `ApplicationMusicPlayer`; macOS 12/13 returns `ERR_PLAYER_UNAVAILABLE` for playback while library reads keep working. |
| **Android** | Native MusicKit for Android SDK (`android/`) | Bundled Apple AARs in `packages/music_kit/android/libs/` (`musickitauth` 1.1.5 + `mediaplayback` 1.1.4). Skips WebView flow completely. |
| **Web** | Direct MusicKit JS v3 (`lib/src/music_kit_web.dart`) | Uses `dart:js_interop` directly in the browser (no WebView). |
| **Windows** | Embedded WebView2 + MusicKit JS (`windows/`) | Hosts `assets/musickit_player.html` over virtual HTTPS origin `https://musickit.local` for Widevine DRM / EME. |
| **Linux** | Embedded WebKitGTK + MusicKit JS (`linux/`) | Hosts `assets/musickit_player.html` with `musicKitBridge` script message handler. |

## Developer Token Configuration (Non-Apple Platforms)

iOS and macOS obtain the Developer Token automatically from Apple entitlements.
Android, Web, Windows, and Linux read the ES256 JWT Developer Token from:

1. Compile-time `--dart-define=APPLE_MUSIC_DEVELOPER_TOKEN=<jwt>` (passed automatically by `MusicKit().configure()`).
2. On Android, also `<meta-data android:name="com.apple.android.music.DEVELOPER_TOKEN" android:value="<jwt>" />` in `AndroidManifest.xml`.
3. Optional runtime override via `MusicKit().configure(developerToken: '...')`.

## Android Native SDK Setup

Apple's official Android AARs are bundled in
`packages/music_kit/android/libs/` so CI can build without an extra download:
- `MusicKitAuth-release-1.1.5.aar`
- `MediaPlayback-release-1.1.4.aar`

They are proprietary and not covered by this repository's license; see
`packages/music_kit/android/libs/README.md`. Point the build at AARs elsewhere
with `-Pmusickit.android.libs=/path/to/aars` or `MUSICKIT_ANDROID_LIBS`.

## Darwin Local Changes (from upstream)

- `MusicKitPluginPlayer.swift` — player methods gated behind `@available(macOS 14, iOS 15)` (`ERR_PLAYER_UNAVAILABLE` on macOS 12/13).
- Added `seekToPosition`, `clearQueue`, `configure`, `unauthorize`, `setVolume`, `duration`, and `error` event channel.
- Bounds-checked `startingAt` and explicit error for unsupported item types.
- `SilentStreamHandler` installed on unavailable event channels.
