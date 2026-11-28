# Apple MusicKit for Android SDK (Local AARs)

Place the official Apple MusicKit for Android SDK AAR files in this directory:

- `musickitauth-release-<version>.aar` (Authentication SDK)
- `mediaplayback-release-<version>.aar` (Media Playback SDK)

## Setup

1. Download the MusicKit for Android SDK bundle from the Apple Developer portal.
2. Copy both `.aar` files into `packages/music_kit/android/libs/`.
3. Provide your Apple Music Developer Token (ES256 JWT) via either:
   - `AndroidManifest.xml`:
     ```xml
     <meta-data
         android:name="com.apple.android.music.DEVELOPER_TOKEN"
         android:value="YOUR_DEVELOPER_TOKEN_JWT" />
     ```
   - Or compile-time `--dart-define=APPLE_MUSIC_DEVELOPER_TOKEN=YOUR_DEVELOPER_TOKEN_JWT`
   - Or runtime `MusicKit().configure(developerToken: '...')`.
4. Rebuild the Android app (`flutter build apk` / `flutter run`).

If the `.aar` files are not present, the plugin still compiles cleanly and reports `ERR_ANDROID_SDK_MISSING` at runtime when Apple Music is invoked.
