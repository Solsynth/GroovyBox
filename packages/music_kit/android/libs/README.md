# Apple MusicKit for Android SDK (Bundled AARs)

These are Apple's official **MusicKit for Android** binary distributions:

| File | Module | Version |
| --- | --- | --- |
| `MusicKitAuth-release-1.1.5.aar` | Authentication (`com.apple.android.sdk.authentication`) | 1.1.5 |
| `MediaPlayback-release-1.1.4.aar` | Playback (`com.apple.android.music.playback`) | 1.1.4 |

They are committed here so CI can build an Android APK that supports Apple
Music without an extra download step. `packages/music_kit/android/build.gradle`
picks up every `*.aar` in this directory.

> **Licensing.** These AARs are proprietary Apple binaries, not open source.
> They are distributed under Apple's MusicKit SDK terms and are **not**
> covered by this repository's GPL license. Do not publish them in a public
> repository or release artifact; keep them in a private repository (or a
> private artifact store) where everyone with access is covered by an Apple
> Developer agreement.

## Updating the SDK

1. Download the MusicKit for Android bundle from the
   [Apple Developer downloads](https://developer.apple.com/download/all/?q=Android%20MusicKit)
   page.
2. Replace the AARs here, keeping the `MusicKitAuth-release-*.aar` and
   `MediaPlayback-release-*.aar` names.
3. Check `MusicKitPlugin.kt` against the new API (`javap` against the AAR is
   the quickest way) — the plugin uses reflection, so a renamed or removed
   class is a runtime failure, not a compile error.

## Building without the AARs in the repository

The AARs can live outside the checkout:

```bash
flutter build apk --release \
  -Pmusickit.android.libs=/absolute/path/to/musickit-aars
```

or with the `MUSICKIT_ANDROID_LIBS` environment variable. If no AAR is
found, the plugin still compiles but reports `ERR_ANDROID_SDK_MISSING` when
Apple Music is used.

## Developer Token

Android has no system-issued MusicKit token. The app fetches one from the
Solar Network Pulsar service at connect time
(`GET /pulsar/apple-music/developer-token`) after the user signs in with
SolarPass, and passes it to `MusicKit().configure(developerToken: ...)`.

For local development a token can also be supplied with:

- `--dart-define=APPLE_MUSIC_DEVELOPER_TOKEN=<jwt>`
- `APPLE_MUSIC_DEVELOPER_TOKEN=<jwt>` in the root `.env` (Gradle copies it
  into the `com.apple.android.music.DEVELOPER_TOKEN` manifest meta-data)
