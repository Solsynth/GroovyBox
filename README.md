# GroovyBox

<p align="center">
  <img src="assets/images/icon-padded.png" width="120" alt="GroovyBox Logo">
</p>

<p align="center">
  <b>A cross-platform music player for your own servers, streaming services, and local library</b>
</p>

<p align="center">
  <a href="LICENSE.txt"><img src="https://img.shields.io/badge/license-GPL--3.0-blue" alt="License"></a>
</p>

<p align="center">
  English · <a href="README_ZH.md">简体中文</a>
</p>

---

GroovyBox is a Flutter music player that brings together your **OpenSubsonic** servers (Navidrome, Jellyfin, Gonic, Airsonic), **Jellyfin**, **Apple Music**, **NetEase Cloud Music**, and **local audio files** in one calm, responsive app. Everything is unified in an on-device library—songs, lyrics, cached metadata, and play history live in a local SQLite database, so your collection stays yours even offline or when switching sources.

There is no setup gate: GroovyBox opens straight into your library and lets you browse, create a Local Files library, or connect servers whenever you are ready.

<p align="center">
  <img src="docs/images/now-playing.png" width="760" alt="GroovyBox Now Playing">
</p>

---

## Table of Contents

- [Features](#features)
- [Getting Started](#getting-started)
- [Tech Stack](#tech-stack)
- [Contributing](#contributing)
- [Licensing](#licensing)

---

## Features

### Music Sources & Unified Library

| Source | Details |
|--------|---------|
| **OpenSubsonic** | Stream from Navidrome, Jellyfin, Gonic, Airsonic, and compatible servers using salted token authentication |
| **Jellyfin** | Native Jellyfin sign-in, browsing, and similar-track recommendations |
| **Apple Music** | Browse personal mixes, recently played, and radio stations, play natively through `ApplicationMusicPlayer` on macOS 14+ and iOS 15+, and create your own endless station from any Apple Music track or album. Requires an active Apple Music subscription; on Android the Apple Music app must be installed and signed in |
| **NetEase Cloud Music** | Connect your own self-hosted [NeteaseCloudMusicApiEnhanced](https://github.com/NeteaseCloudMusicApiEnhanced/api-enhanced) bridge with QR sign-in, daily mixes, red-heart favorites, and catalog search |
| **Local Audio** | Create a Local Files library in a folder you choose (or in app storage where the platform cannot share one), then add songs to it; embedded tags, covers, and lyrics are extracted automatically into your library |

Two servers carrying the same song are linked to a single canonical track—keeping your lyrics and play history intact even if a source is removed or replaced.

### Playback & Smart Shuffle

- **Seamless Queue & Controls**: Visible queue shuffling, media session integration (lock screen, notifications, headset buttons), and full-player keyboard shortcuts (`Space`, `Escape`, arrow keys, `Shift+Arrows`, `L`)
- **Infinite Playback**: Automatically appends similar tracks from your connected library when the queue ends
- **Cross-Library Fallback & Preferred Library**: Choose a preferred library for playback, or automatically fall back to another connected copy when a track is unavailable or preview-only
- **Smart Shuffle**: Builds a balanced mix from your favorites, listening history, and curated shelves, interleaving artists and grouping tracks by mood and genre

### Synced Lyrics & Translation

- **Apple Music–Style Lyrics**: Timed lines with tap-to-seek, keeping the screen awake while viewing lyrics
- **Multi-Source Resolution**: Automatically resolves synced lyrics from NetEase, [LRCLIB](https://lrclib.net), Apple Music, and local tags
- **Romanization & Translation**: Local dictionary romanization plus optional AI-powered line-by-line translations via Solar Network, cached locally for instant offline replay

### Offline-First & Downloads

- **Offline Downloads**: Download tracks, entire albums, or playlists to play without any network connection; downloads persist even if a server is disconnected
- **Automatic Response Caching**: Browse cached library pages when offline with clear status indicators

### Design & Customization

- **Dynamic Color**: Automatically extracts a seed color from the currently playing album cover to theme the entire interface
- **Island Cards**: Floating tab capsule and morphing now-playing dock paired with clean, legible tonal cards
- **Customizable Explore & Stats**: Reorder or collapse Explore shelves, pin playlists, and view listening statistics (total plays, time listened, top tracks, and top artists)
- **Bilingual**: Supports English and 简体中文

---

## Getting Started

### First Run

Launch GroovyBox and either create a Local Files library or connect a source:

- **Local Files**: Create a library from a folder the platform lets you pick, or let GroovyBox keep it in app storage, then add songs from the library's own page.
- **OpenSubsonic / Jellyfin**: Enter your server address, username, and password, then tap **Test connection** or **Connect**.
- **Apple Music**: Tap **Connect** to authorize MusicKit on your device (requires macOS 14+ or iOS 15+ for playback). An active Apple Music subscription is required; on Android, install the Apple Music app and sign in first. Android, Web, Windows and Linux get the MusicKit developer token from Solar Network, so sign in with SolarPass when prompted.
- **NetEase Cloud Music**: Point to your self-hosted [NeteaseCloudMusicApiEnhanced](https://github.com/NeteaseCloudMusicApiEnhanced/api-enhanced) root URL (e.g. `http://host:3000`) and scan the QR code.

### Building from Source

#### Prerequisites

- [Flutter SDK](https://flutter.dev) (Dart SDK ^3.13.5)

#### Run & Build

```bash
# Install dependencies
flutter pub get

# Android builds only: patch cargokit for Gradle 9 / AGP 9 compatibility
dart tool/patch_cargokit.dart

# Generate routes and Riverpod providers
dart run build_runner build

# Analyze and test
flutter analyze
flutter test

# Run on macOS (or your target platform)
flutter run -d macos

# Optional: fetch the example library plugins (a separate repository)
git submodule update --init

# Mock Mode for App Store/demo screenshots: the wrapper bundles the demo
# artwork for this invocation only; release builds never include it.
dart run tool/mock.dart run -d macos
```

Release builds can be created with `flutter build <platform>`. In-app update checks and release notes are powered by Solsynth Express (overridable via `--dart-define=DISTRIBUTION_PRODUCT_ID=<uuid>` and `DISTRIBUTION_API_BASE_URL`).

---

## Tech Stack

| Layer | Technology |
|-------|------------|
| **Framework** | Flutter with Material 3 |
| **State** | Riverpod + flutter_hooks |
| **Navigation** | auto_route |
| **Database** | Drift (SQLite) |
| **Playback** | media_kit + audio_service + MusicKit |
| **Styling** | material_color_utilities |
| **Updates** | solsynth_express |
| **Desktop** | multiview_desktop |
| **Fonts** | Nunito (SIL OFL 1.1, see `assets/fonts/OFL.txt`) |

---

## Contributing

We welcome contributions! Please read our [Code of Conduct](./CODE_OF_CONDUCT.md) and agree to the [Solsynth Contributor License Agreement (CLA)](https://solsynth.dev/legal/contributor-license) before participating.

---

## Licensing

This project is licensed under the GNU General Public License v3.0 (GPL-3.0).

If you fork this project or redistribute modified versions of this software, you must comply with the GPL-3.0 license terms, including:

- Including a copy of the original license
- Preserving existing copyright notices and attribution
- Clearly stating any modifications you made
- Making the corresponding source code available under GPL-3.0 when distributing binaries

Original authorship and copyright attribution to LittleSheep, Solsynth, and this repository's contributors must be retained where applicable.

Please note that the GPL-3.0 license applies to the software source code only. Certain assets, logos, icons, branding materials, and trademarks may be licensed separately and are not automatically covered under the same terms.

Third-party deployments, forks, and derivative builds must not impersonate or present themselves as an official Solsynth / GroovyBox distribution.

See [LICENSE.txt](./LICENSE.txt) for the full license text.

---

<p align="center">
  Made by LittleSheep with ❤️
</p>
