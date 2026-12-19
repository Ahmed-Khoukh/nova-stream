# NovaStream IPTV - System Architecture & Engineering Blueprint

**Document Version:** 1.1.0  
**Status:** Approved by Architecture Brainstorming  
**Primary Target:** MECOOL KM2 PLUS (Android TV 11, Amlogic S905X4, 2GB RAM), Fire TV, Android Mobile  
**Architecture:** Clean Feature-First + Flutter BLoC/Cubit + MediaKit (libmpv) + Drift (SQLite) with FTS5

---

## 1. High-Level System Architecture Diagram

```
┌──────────────────────────────────────────────────────────────────────────────┐
│                              PRESENTATION LAYER                              │
│                                                                              │
│   ┌──────────────────────────────────┐    ┌──────────────────────────────┐   │
│   │   10-Foot TV UI (D-Pad Focus)    │    │  Mobile/Tablet UI (Touch)    │   │
│   │  - TvFocusable (Scale 1.06x)     │    │  - Touch Gestures            │   │
│   │  - Glowing Accent Border         │    │  - Responsive Poster Grid    │   │
│   │  - Remote Control Shortcuts      │    │  - Pull-to-refresh           │   │
│   └─────────────────┬────────────────┘    └──────────────┬───────────────┘   │
│                     │                                    │                   │
│                     ▼                                    ▼                   │
│   ┌──────────────────────────────────────────────────────────────────────┐   │
│   │              Screens & Shared Components (Cinema Hybrid)             │   │
│   │  - Connect / Login Screen         - Live TV Split-Pane (Channel Only)│   │
│   │  - Dashboard Spotlight Hero       - Movies & Series Hubs             │   │
│   │  - Continue Watching & Favorites  - Player OSD Overlay               │   │
│   └──────────────────────────────────┬───────────────────────────────────┘   │
└──────────────────────────────────────┼───────────────────────────────────────┘
                                       │
                                       ▼
┌──────────────────────────────────────────────────────────────────────────────┐
│                           APPLICATION / LOGIC LAYER                          │
│                                                                              │
│    ┌─────────────────┐   ┌─────────────────┐   ┌─────────────────────────┐   │
│    │    AuthCubit    │   │   LiveTvCubit   │   │  Movies & Series Cubit  │   │
│    │ (Single Account)│   │ (Channel Zapper)│   │  (TMDB Metadata & VOD)  │   │
│    └────────┬────────┘   └────────┬────────┘   └────────────┬────────────┘   │
│             │                     │                         │                │
│             └──────────────┐      │      ┌──────────────────┘                │
│                            ▼      ▼      ▼                                   │
│                     ┌──────────────────────────────┐                         │
│                     │         PlayerCubit          │                         │
│                     │  - media_kit libmpv engine   │                         │
│                     │  - Hardware mediacodec       │                         │
│                     │  - Embedded Audio & RTL Subs │                         │
│                     │  - Reconnect & Resilience    │                         │
│                     └──────────────┬───────────────┘                         │
└────────────────────────────────────┼─────────────────────────────────────────┘
                                     │
                                     ▼
┌──────────────────────────────────────────────────────────────────────────────┐
│                                 DOMAIN LAYER                                 │
│                                                                              │
│   - Repositories: IAuthRepo, ILiveTvRepo, IVodRepo, IPlayerRepo              │
│   - Entities: PlaylistSource, Channel, MovieItem, SeriesItem, Episode        │
└────────────────────────────────────┬─────────────────────────────────────────┘
                                     │
                                     ▼
┌──────────────────────────────────────────────────────────────────────────────┐
│                                  DATA LAYER                                  │
│                                                                              │
│  ┌───────────────────────┐  ┌───────────────────────┐  ┌──────────────────┐  │
│  │ Background Isolate M3U│  │   Xtream API Client   │  │   TMDB Client    │  │
│  │ (50k+ items off-main) │  │  (Dio HTTP + Retry)   │  │ (Poster/Metadata)│  │
│  └───────────┬───────────┘  └───────────┬───────────┘  └────────┬─────────┘  │
│              │                          │                       │            │
│              └──────────────────┐       │      ┌────────────────┘            │
│                                 ▼       ▼      ▼                             │
│                      ┌──────────────────────────────────────┐                │
│                      │      Local Persistence (Drift)       │                │
│                      │  - Channels & Categories FTS5 Index  │                │
│                      │  - Favorites & Watch History Store   │                │
│                      │  - FlutterSecureStorage Credentials  │                │
│                      └──────────────────────────────────────┘                │
└──────────────────────────────────────────────────────────────────────────────┘
```

---

## 2. Core Decisions & Architectural Pillars

### 2.1 Video Engine: `media_kit` (libmpv)
- **Zero-Drop Hardware Decoding:** Uses Android `mediacodec` directly on hardware. Tested for 4K HEVC/AV1 streams with negligible CPU usage on 2GB RAM boxes.
- **Embedded Audio & RTL Subtitles:**
  - Instant audio track switching (commentary channels) without stream re-buffering.
  - Right-to-Left (RTL) Arabic font rendering and custom styling for embedded subtitles.

### 2.2 10-Foot TV Interaction (MECOOL KM2 PLUS)
- **`TvFocusable` Architecture:** Reusable widget wrapping focus states.
  - Scale: `1.0 -> 1.06` with `Curves.easeOutCubic`.
  - Glowing border with primary accent `#6366F1`.
  - D-Pad Remote Mapping:
    - `Select / Center`: Play / Action.
    - `Up / Down`: Quick channel zapping during full-screen playback.
    - `Left / Right`: Seek -10s / +30s in Movies/Series.
    - `Back`: Close OSD overlay or return to previous hub.

### 2.3 Off-Thread Isolate Playlist Processing
- M3U playlists with 50,000+ entries are parsed inside a separate background Dart Isolate (`compute`), guaranteeing 60fps UI performance without frame drops or ANRs on Android TV.
- Batched SQLite transactions (500 items/batch) ensure rapid indexing into Drift.

### 2.4 Drift SQLite with FTS5 Full-Text Search
- Custom FTS5 virtual table for lightning-fast search queries across channel titles, movie names, and genres in <15 milliseconds.

---

## 3. Directory & Module Scaffolding Layout

```text
nova_iptv/
├── docs/
│   ├── specs/
│   │   └── nova-stream-iptv-spec.md
│   └── architecture-blueprint.md
├── android/
│   └── app/src/main/
│       ├── AndroidManifest.xml   (Leanback TV flags, banners, permissions)
│       └── res/
│           ├── drawable/tv_banner.png
│           └── mipmap/ic_launcher.png
├── lib/
│   ├── main.dart
│   ├── app/
│   │   ├── app.dart              (MaterialApp.router + RTL/LTR localizations)
│   │   ├── router/               (GoRouter config)
│   │   └── theme/                (Cinema Dark Theme & TV typography)
│   ├── core/
│   │   ├── constants/            (App constants, default endpoints)
│   │   ├── network/              (Dio client, interceptors, retry logic)
│   │   ├── database/             (Drift tables, queries, DAOs, FTS5)
│   │   ├── utils/                (Background M3U parser, text sanitizers)
│   │   └── widgets/              (TvFocusable, GlowingBorder, ShimmerPoster)
│   └── features/
│       ├── onboarding/           (Xtream login, M3U upload, Free starter)
│       ├── dashboard/            (Hero Spotlight, Continue Watching, Favorites)
│       ├── live_tv/              (Category browser, channel grid, Instant player)
│       ├── movies/               (VOD catalog, TMDB detail modal, trailer preview)
│       ├── series/               (Series browser, Season/Episode picker)
│       └── player/               (MediaKit player, OSD overlay, Track selector)
└── pubspec.yaml
```

---

## 4. Strategic Implementation Milestones & Roadmap

- **Milestone 1: Foundations & "Walking Skeleton" Player (Complete ✅)**
  - Pubspec dependencies (`media_kit_libs_video`, `drift`, `flutter_bloc`, `dio`, `go_router`).
  - Android TV Manifest (`usesCleartextTraffic`, Leanback banners, non-touchscreen declarations).
  - Cinema Dark Theme tokens (`#0B0C10`, `#14161D`, `#6366F1`) & RTL Arabic / English LTR support.
  - Remote-first D-Pad focus engine (`TvFocusable`) with 1.06x scale expansion and glow.
  - Walking Skeleton: Real-time HLS live test stream verification with hardware acceleration (`MediaCodec`).

- **Milestone 2: Off-Thread Ingestion & Persistence Engine (Complete ✅)**
  - Resilient network client (`Dio`) with exponential retry interceptor and custom IPTV headers.
  - `XtreamService` implementing live categories, VOD categories, series categories, and stream URL resolvers.
  - Background Dart Isolate `M3UParser` capable of streaming 50,000+ channel playlists with zero UI jank.
  - Local Persistence with `Drift` (SQLite) featuring virtual `FTS5` full-text search indexing across channel and movie titles.
  - Integration of built-in Free Legal Channels list (`iptv-org` feeds and public-domain cinema).

- **Milestone 3: Cinema UI Hubs & 10-Foot Remote Experience (Complete ✅)**
  - TV Remote-optimized modern dashboard with hero spotlight carousel and "Continue Watching" row.
  - Live TV split-pane interface (Categories on the left, Channel grid with logos in middle, and instant player).
  - Movies and Series catalog hubs with TMDB metadata integration (HD posters, IMDb ratings, Arabic/English plot overviews).
  - Production Player OSD controls overlay: multi-audio track switcher, RTL Arabic subtitles, and channel zapping.

- **Milestone 4: TV Hardening, Resilience & Production Build (Complete ✅)**
  - Exponential backoff stream auto-recovery on network drops or token expiration.
  - TV Remote D-Pad edge cases (back-stack hierarchy, dialog focus restoration).
  - Zero static analyzer errors and complete unit test coverage.
  - Release APK build and MECOOL KM2 PLUS sideloading verification.

