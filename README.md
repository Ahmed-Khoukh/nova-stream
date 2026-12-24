<div align="center">

<img src="assets/icon/tv_banner.png" alt="NovaStream Banner" width="560" />

# NovaStream

**Fast, D-Pad-ready IPTV & streaming player built with Flutter and `libmpv` for Android TV and mobile.**

[![Version](https://img.shields.io/badge/version-1.0.2-6366F1?style=flat-square)](https://github.com/Ahmed-Khoukh/nova-stream/releases)
[![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?style=flat-square&logo=flutter&logoColor=white)](https://flutter.dev)
[![Platform](https://img.shields.io/badge/platform-Android%20%7C%20Android%20TV%20%7C%20Windows-14161D?style=flat-square)](#download--install)

</div>

---

## Features

- **10-Foot Android TV UI & Remote Navigation** — Collapsible left navigation rail (`Home`, `Live TV`, `Movies`, `Series`, `Free Cinema`, `Playlist`) on wide screens (`>= 840dp`), full D-Pad Left/Right rail escape, glowing focus states (`1.06x` scale), channel zapping, and Back-button OSD handling.
- **Mobile & Tablet Layout** — Clean hub-and-spoke interface with a dedicated `My IPTV` / `Free Cinema` switcher on Xtream/M3U accounts and zero truncated labels.
- **Xtream Codes & M3U Support** — Credential-free local `xtream://` references backed by encrypted `SessionVault`, sequential catalog sync with HTTP `429`/5xx backoff retry, and off-thread Isolate M3U parsing for large playlists.
- **Free Live TV & Free Cinema** — Out-of-the-box legal live news & sports feeds (Al Jazeera, DW, France 24, Sky News Arabia, Red Bull TV) plus TMDB-powered movie and TV series discovery.
- **Hardware-Accelerated Video (`media_kit` / `libmpv`)** — Multi-audio track switching, automatic original audio selection, synchronized Arabic RTL subtitles, and automatic fallback streams on failure.
- **Offline SQLite Catalog (Drift)** — Batched local indexing, instant substring search, favorites, and deduplicated Continue Watching across movies, TMDB series, and Xtream series episodes.

---

## Download & Install

Grab the APK matching your device architecture from the [Releases](https://github.com/Ahmed-Khoukh/nova-stream/releases) page:

| APK File | Best For |
| :--- | :--- |
| `app-arm64-v8a-release.apk` | Most modern Android phones & 64-bit Android TV boxes (recommended) |
| `app-armeabi-v7a-release.apk` | Older 32-bit Android phones & budget TV boxes |
| `app-x86_64-release.apk` | Android emulators & x86_64 devices |

> **Application ID:** `com.ahmedkhoukh.novastream`

---

## Tech Stack

| Layer | Technology |
| :--- | :--- |
| Framework | Flutter 3.x / Dart 3.12+ |
| State Management | `flutter_bloc` (Cubit) |
| Video Engine | `media_kit` + `media_kit_video` (`libmpv`, `mediacodec`) |
| Local Database | `drift` (SQLite) |
| Networking | `dio` with `RetryInterceptor` (`429` / `5xx` / timeout backoff) |
| Routing | `go_router` (`ShellRoute` TV shell) |
| Security | Encrypted credential storage (`SessionVault`) |

---

## Build From Source

```bash
git clone https://github.com/Ahmed-Khoukh/nova-stream.git
cd nova-stream
flutter pub get
dart analyze
flutter test --no-pub
```

### Build Split-per-ABI Release APKs

```bash
flutter build apk --release --split-per-abi
```

Output APKs are written to `build/app/outputs/flutter-apk/`.

> **Release Signing:** If `android/key.properties` is absent, release builds automatically fall back to debug signing so anyone can clone and build immediately. To sign with your own keystore, create `android/key.properties` pointing to your `.jks` file (gitignored).

### Optional Environment Defines

```bash
flutter run --dart-define=TMDB_API_KEY=your_tmdb_key --dart-define=SUBDL_API_KEY=your_subdl_key
```

---

## Disclaimer

NovaStream is a media player and does **not** host, provide, or sell any IPTV subscriptions, channels, or copyrighted media. Users are responsible for providing their own legally obtained playlists or streams. The built-in Free Live TV channels consist only of publicly available official broadcasts.

---

<div align="center">
Made by <strong>Ahmed Khoukh</strong>
</div>
