# NovaStream IPTV - Production-Ready Multi-Platform Player Specification

**Version:** 1.1.0 (Refined via Brainstorming Phase)  
**Target Platforms:** Android TV & Amazon Fire TV (Primary 10-Foot UI), Android Mobile (Touch Responsive)  
**Primary Hardware Reference:** MECOOL KM2 PLUS (Android TV 11, Amlogic S905X4, 2GB RAM)  
**Cost Profile:** 100% Free / Zero Infrastructure Cost (Client-side architecture)  
**Primary Languages/Locales:** Arabic (RTL) & English (LTR), Multi-language worldwide content  

---

## 1. Executive Summary & Goals

### 1.1 Goal
NovaStream is an ultra-fast, modern, cinema-grade IPTV client application built for Android TV (remote-first 10-foot UI) and Android Mobile. It allows users to browse, search, and stream Live TV channels, Movies (VOD), and TV Series with zero latency, multi-audio channel switching, and instant playback.

### 1.2 Zero-Cost Infrastructure Model
- **No Video Server Costs:** Streams are played client-to-CDN directly using standard HLS (`.m3u8`), MPEG-TS (`.ts`), and MP4/MKV progressive streams provided by user playlists or Xtream Codes servers.
- **No Database Server Costs:** 100% local-first data architecture powered by Drift (SQLite) with FTS5 (Full-Text Search) caching categories, channels, watch history, and favorites locally on the device with a low RAM footprint (<150MB).
- **Free External APIs:** TMDB API (Free tier) for high-definition movie posters, backdrop artwork, plot overviews in Arabic and English, and cast details.
- **Free Legal Starter Content:** Bundled integration with public, verified legal streams from `iptv-org` (thousands of free-to-air global broadcast channels) and Internet Archive public-domain cinema for immediate out-of-the-box testing.

---

## 2. Core Functional Requirements & Scoping

### 2.1 Playlist & Authentication Engine (Lean Single Account)
- **Xtream Codes API Client:**
  - Login with Server URL, Username, and Password.
  - Endpoints consumed:
    - `/player_api.php?username=...&password=...` (Account status, server info, expiration date).
    - `&action=get_live_categories` & `&action=get_live_streams`
    - `&action=get_vod_categories` & `&action=get_vod_streams`
    - `&action=get_vod_info&vod_id=...` (Detailed metadata, stream format)
    - `&action=get_series_categories` & `&action=get_series`
    - `&action=get_series_info&series_id=...` (Seasons, episodes, release years)
- **M3U / M3U8 Background Parser:**
  - Fast streaming parser running inside a dedicated background Dart Isolate (`compute`) handling large playlists (50,000+ items) without blocking the UI thread or triggering Android TV ANR dialogs.
  - Extracts `#EXTINF` tags: `tvg-id`, `tvg-name`, `tvg-logo`, `group-title`, and stream URLs.
- **Free Starter Mode:**
  - One-tap "Explore Free Channels & Movies" button for immediate out-of-the-box streaming without requiring private credentials.
- **Single Master Account:**
  - Clean, dedicated connection to one active provider at a time with easy "Switch / Logout" capability.

### 2.2 Video Playback Engine (`media_kit` / `libmpv`)
- **Hardware Acceleration:** Native `mediacodec` hardware decoding pipeline on Android TV / Fire TV (offloading video decoding to the Amlogic S905X4 chip).
- **Supported Formats:** HLS (`.m3u8`), MPEG-TS (`.ts`), MPEG-DASH (`.mpd`), RTSP, RTMP, HTTP progressive (`.mp4`, `.mkv`).
- **Audio Track Selector:** Instant switching between original audio and commentary/dubbed tracks (e.g., Arabic Commentary 1, Arabic Commentary 2, English).
- **Embedded Subtitle Engine:** Instant switching for embedded subtitles (SRT, WebVTT, ASS/SSA) with Right-to-Left (RTL) Arabic font rendering and configurable text styling.
- **Aspect Ratio Control:** 16:9, 4:3, Zoom, Stretch, Original.
- **Stream Resilience:** Exponential backoff auto-reconnect on network drops or token timeouts.
- **Playback Memory:** Saves resume timestamps for Movies and TV Series episodes.

### 2.3 TV & Remote Navigation (10-Foot UI)
- Fully accessible via standard TV D-Pad remote control (Up, Down, Left, Right, Center/OK, Back).
- Clear focused state styling (1.06x scale expansion, glowing accent border, smooth cubic transitions).
- On-screen playback overlay (OSD) that auto-hides after 4 seconds of inactivity.
- Fast channel zapping with Up/Down buttons while watching Live TV without exiting the player.

### 2.4 Live TV Scope (Channel-Only MVP)
- Fast channel zapping with channel logos and category filtering.
- Lightweight and stable: skips complex XMLTV schedule tables for MVP to guarantee instantaneous startup and minimal RAM usage.

### 2.5 Metadata Enrichment (TMDB API)
- Background query to TMDB using sanitized stream titles.
- Fetches HD posters, backdrop artwork, IMDb ratings, release date, runtime, genres, trailers, and Arabic/English plot overviews.

---

## 3. Screen Flow & User Interface Design (Modern Cinema Hybrid)

```
                    ┌───────────────────────────┐
                    │   Onboarding / Connect    │
                    │ - Xtream Codes Login      │
                    │ - M3U URL / File Upload   │
                    │ - Free Legal Starter Mode │
                    └─────────────┬─────────────┘
                                  │
                                  ▼
                    ┌───────────────────────────┐
                    │      Home Dashboard       │
                    │ - Spotlight Hero Banner   │
                    │ - Continue Watching (VOD) │
                    │ - Favorite Channels Row   │
                    │ - Trending Movies/Series  │
                    └─────────────┬─────────────┘
         ┌────────────────────────┼────────────────────────┐
         ▼                        ▼                        ▼
┌──────────────────┐     ┌──────────────────┐     ┌──────────────────┐
│   Live TV Hub    │     │    Movies Hub    │     │    Series Hub    │
│ - Category List  │     │ - Category/Genre │     │ - Category/Genre │
│ - Channel Grid   │     │ - Movie Posters  │     │ - Series Posters │
│ - Instant Player │     │ - Movie Details  │     │ - Seasons & Eps  │
└────────┬─────────┘     └────────┬─────────┘     └────────┬─────────┘
         │                        │                        │
         └────────────────────────┼────────────────────────┘
                                  │
                                  ▼
                    ┌───────────────────────────┐
                    │    Full-Screen Player     │
                    │ - OSD Controls & D-Pad    │
                    │ - Audio & Subtitle Menus  │
                    │ - Aspect Ratio & Zapping  │
                    └───────────────────────────┘
```

### Key Screens & Components:
1. **Connect / Account Screen:** Clean card-based login supporting Xtream parameters, M3U URL/file, and one-click Demo mode.
2. **Dashboard / Home:** Netflix/Apple TV-style carousel banner highlighting top content, "Continue Watching" row, and recently played channels.
3. **Live TV Screen:** Split-pane interface (Categories on the left, Channel list with logos in the middle, and live preview on the right).
4. **Movies (VOD) Screen:** Visual poster grid with instant search bar, genre filtering, sorting (A-Z, Year, Rating), and a rich Movie Detail modal (trailer, overview, Play button).
5. **Series Screen:** Show browser leading to a dedicated Series Detail page with Season dropdown and Episode cards showing thumbnails and runtimes.
6. **Video Player Overlay (OSD):** Modern translucent control bar with play/pause, seek bar, audio selector, subtitle picker, aspect ratio, and channel switcher drawer.

---

## 4. Architecture & Tech Stack

### 4.1 Architectural Pattern: Feature-First Clean Architecture

```
lib/
├── app/
│   ├── app.dart                   # Root MaterialApp with RTL & LTR support
│   ├── config/
│   │   ├── router.dart            # GoRouter configuration
│   │   ├── theme.dart             # Cinema Dark Mode theme tokens
│   │   └── constants.dart         # Defaults and API keys
├── core/
│   ├── network/
│   │   ├── api_client.dart        # Dio HTTP client with interceptors
│   │   └── retry_interceptor.dart # Resilient network reconnection
│   ├── storage/
│   │   ├── database.dart          # Drift SQLite schema with FTS5 search
│   │   └── secure_storage.dart    # Encrypted credential storage
│   ├── utils/
│   │   ├── m3u_parser.dart        # Chunked background Isolate M3U parser
│   │   └── text_helpers.dart      # RTL Arabic string sanitization
│   └── widgets/
│       ├── tv_focusable.dart      # TV D-Pad focus-aware card with glow & scale
│       └── custom_dialog.dart
└── features/
    ├── onboarding/
    │   ├── data/ (XtreamAuthRepository)
    │   ├── logic/ (AuthCubit)
    │   └── ui/ (ConnectScreen)
    ├── dashboard/
    │   ├── logic/ (DashboardCubit)
    │   └── ui/ (DashboardScreen, HeroSpotlightBanner)
    ├── live_tv/
    │   ├── data/ (LiveTvRepository)
    │   ├── logic/ (LiveTvCubit)
    │   └── ui/ (LiveTvScreen, ChannelTile)
    ├── movies/
    │   ├── data/ (MoviesRepository, TmdbService)
    │   ├── logic/ (MoviesCubit, MovieDetailsCubit)
    │   └── ui/ (MoviesScreen, MovieDetailModal)
    ├── series/
    │   ├── data/ (SeriesRepository)
    │   ├── logic/ (SeriesCubit, SeriesDetailsCubit)
    │   └── ui/ (SeriesScreen, SeasonEpisodePicker)
    └── player/
        ├── data/ (PlayerSettingsRepository)
        ├── logic/ (PlayerCubit)
        └── ui/ (VideoPlayerView, PlayerControlsOverlay, TrackSelectorSheet)
```

### 4.2 Tech Stack Selection
| Component | Selection | Justification |
| :--- | :--- | :--- |
| **Framework** | Flutter 3.x (Dart 3) | Native 60fps performance on Android & Android TV |
| **State Management** | `flutter_bloc` / Cubit | Predictable state machine for video playback and UI state |
| **Video Engine** | `media_kit` + `media_kit_video` | libmpv backend, hardware acceleration, multi-audio & subtitle tracks |
| **Networking** | `dio` | HTTP client with timeout management and request cancellation |
| **Local Database** | `drift` (SQLite) with FTS5 | Relational SQL queries for fast category indexing, bookmarks, and watch history |
| **Navigation** | `go_router` | Declarative routing supporting deep links and TV back-button stack |
| **Metadata API** | TMDB API v3 | Free comprehensive metadata for international cinema and TV |
| **Localization** | `flutter_localizations` + `intl` | Built-in Arabic (RTL) & English (LTR) language support |

---

## 5. Data Models

### 5.1 Account / Playlist Source
```dart
class PlaylistSource {
  final String id;
  final String name;
  final PlaylistType type; // xtream, m3u, freeDemo
  final String? serverUrl;
  final String? username;
  final String? password;
  final String? m3uUrl;
  final DateTime createdAt;
  final DateTime? expiresAt;
}
```

### 5.2 Stream Channel / VOD Item
```dart
class StreamItem {
  final String id;
  final String title;
  final String streamUrl;
  final String? logoUrl;
  final String categoryId;
  final String categoryName;
  final ContentType type; // live, movie, seriesEpisode
  final double? rating;
  final int? releaseYear;
  final String? plotOverview;
  final Duration? duration;
  final Duration? lastPlaybackPosition;
}
```

---

## 6. Phased Implementation Roadmap (4 Strategic Milestones)

### Milestone 1: Foundations & "Walking Skeleton" Player (Complete ✅)
- Add foundational dependencies with native libmpv hardware video libraries (`media_kit_libs_video`).
- Android TV Manifest: leanback support, non-touchscreen, banner, and cleartext HTTP streaming permissions.
- Cinema Dark Theme tokens (`#0B0C10`, `#14161D`, `#6366F1`) and RTL Arabic / English LTR support.
- Core 10-foot remote focus engine widget (`TvFocusable`) with 1.06x scale expansion and glow.
- Walking Skeleton: Real-time HLS live test stream verification with hardware acceleration (`MediaCodec`).

### Milestone 2: Off-Thread Ingestion & Persistence Engine (Next 🚀)
- Resilient network client (`Dio`) with exponential retry interceptor and custom IPTV headers.
- `XtreamService` implementing live categories, VOD categories, series categories, and stream URL resolvers.
- Background Dart Isolate `M3UParser` capable of streaming 50,000+ channel playlists with zero UI jank.
- Local Persistence with `Drift` (SQLite) featuring virtual `FTS5` full-text search indexing across channel and movie titles.
- Integration of built-in Free Legal Channels list (`iptv-org` feeds and public-domain cinema).

### Milestone 3: Cinema UI Hubs & 10-Foot Remote Experience (Complete ✅)
- TV Remote-optimized modern dashboard with hero spotlight carousel and "Continue Watching" row.
- Live TV split-pane interface (Categories on the left, Channel grid with logos in middle, and instant player).
- Movies and Series catalog hubs with TMDB metadata integration (HD posters, IMDb ratings, Arabic/English plot overviews).
- Production Player OSD controls overlay: multi-audio track switcher, RTL Arabic subtitles, and channel zapping.

### Milestone 4: TV Hardening, Resilience & Production Build (Complete ✅)
- Exponential backoff stream auto-recovery on network drops or token expiration.
- TV Remote D-Pad edge cases (back-stack hierarchy, dialog focus restoration).
- Zero static analyzer errors and complete unit test coverage.
- Release APK build and MECOOL KM2 PLUS sideloading verification.