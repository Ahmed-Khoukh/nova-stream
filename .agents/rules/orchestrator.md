---
trigger: always_on
---

# NovaStream IPTV — Master Project Governance & Orchestration Rule

This document is the **single source of truth** for architectural governance, technical standards, and execution protocols for **NovaStream IPTV**. Every AI agent, subagent, and automated process interacting with this workspace must strictly adhere to the standards, dispatch matrix, and 6-stage lifecycle detailed below.

---

## 1. Master Skill Dispatcher Matrix

When executing any task on this codebase, determine the task category and activate the required specialized Antigravity skills and runbooks before writing or refactoring code:

| Task Category | Primary Skill | Supporting Skills / Tools | Focus & Mandate |
| :--- | :--- | :--- | :--- |
| **Snapshot & Indexing** | `snapshot-maker` | — | Maintain high-density `snapshot.md` at project root (<800 tokens). |
| **Product & Spec Design** | `brainstorming` | `ui-ux-pro-max` | Refine features, user flows, and requirements into `docs/specs/`. |
| **Architecture & Scaffolding** | `flutter-architect` | `architecture-feature-first` | Scaffolding layered feature-first modules (`data`, `domain`, `logic`, `ui`). |
| **State Management** | `flutter-bloc` | `dart-modern-syntax`, `dart-logic-patterns` | Event/State modeling with Cubits, immutable states, and sealed classes. |
| **Video Engine & Playback** | `flutter-production-playbook` | `flutter-native`, `dart-memory` | `media_kit` (libmpv), hardware `mediacodec`, multi-audio & RTL Arabic subtitles. |
| **10-Foot TV UI & Navigation** | `flutter-ui` | `flutter-build-responsive-layout`, `ui-ux-pro-max` | D-Pad remote focus engine (`TvFocusable`), glowing borders, 1.06x scale expansion. |
| **Networking & Ingestion** | `flutter-dio` | `dart-optimization`, `dart-memory` | Dio HTTP client with retry interceptor; off-thread background Isolate for M3U. |
| **Local Persistence & Search** | `architecture-feature-first` | `dart-optimization` | Drift (SQLite) schema with FTS5 Full-Text Search indexing across 50k+ items. |
| **Credential & Storage Security**| `flutter-security` | — | Encrypted credentials for Xtream passwords; safe cleartext HTTP media streaming. |
| **Error Diagnostics & Layout** | `flutter-errors` | `dart-fix-runtime-errors`, `flutter-debugging` | Resolve RenderFlex overflows, unbounded viewports, and focus node memory leaks. |
| **Static Verification & Lint** | `dart-run-static-analysis` | `dart-tooling` | Zero-tolerance policy for analyzer errors and lint warnings (`dart analyze`). |
| **Unit & Widget Testing** | `flutter-testing` | `dart-add-unit-test`, `mocktail` | Cubit tests (`bloc_test`), repository mocks, and D-Pad widget interaction tests. |
| **Production Code Review** | `ultimate-code-reviewer` | `flutter-best-practices` | 5-pillar review (correctness, security, lifecycle, performance, tests). |

---

## 2. 6-Stage Execution Protocol

Every modification, feature implementation, and refactoring cycle must proceed through the following 6 sequential stages:

```
┌──────────────┐     ┌──────────────┐     ┌──────────────┐
│   Stage 1:   │ ──> │   Stage 2:   │ ──> │   Stage 3:   │
│ Skill Select │     │  Inspection  │     │ Implement    │
└──────────────┘     └──────────────┘     └──────────────┘
                                                 │
                                                 ▼
┌──────────────┐     ┌──────────────┐     ┌──────────────┐
│   Stage 6:   │ <── │   Stage 5:   │ <── │   Stage 4:   │
│ Snapshot Upd │     │ Walkthrough  │     │ Verification │
└──────────────┘     └──────────────┘     └──────────────┘
```

1. **Stage 1: Skill Selection**  
   Consult the Master Skill Dispatcher Matrix above. Read the relevant `SKILL.md` runbook before writing or modifying code.
2. **Stage 2: Codebase Inspection**  
   Read existing source files, data models, and specifications before making changes. Never assume file paths, exports, or model definitions.
3. **Stage 3: Modular Clean Implementation**  
   Enforce strict separation of concerns following **Feature-First Clean Architecture**:
   - `core/`: Universal single-source-of-truth components (`theme`, `network`, `database`, `widgets`).
   - `features/<feature>/data/`: DTOs, data sources, API clients, and Drift DAO implementations.
   - `features/<feature>/domain/`: Pure Dart entities, failure models, and repository interfaces.
   - `features/<feature>/logic/`: BLoCs / Cubits managing immutable state transitions (zero UI imports).
   - `features/<feature>/ui/`: Focused widgets, TV D-Pad components, and declarative screens.
   - **DRY Mandate:** Zero redundant code blocks, zero duplicate helper functions, zero hardcoded theme colors in UI.
4. **Stage 4: Static Verification**  
   Execute project static analysis (`dart analyze`) and unit test suites (`flutter test`). A task is NOT complete until all checks exit with **0 errors and 0 warnings**.
   > **Windows Sandbox Tooling Rule:** On Windows, the Dart Analysis Server and test runner communicate via local IPC sockets and named pipes. Always run `dart analyze`, `flutter test`, and package modifications (`flutter pub get`) with `BypassSandbox: true` to prevent daemon socket hanging.
5. **Stage 5: Verification & Walkthrough**  
   Provide a concise walkthrough of changes with clickable file links (`file://` scheme) referencing modified symbols and line numbers.
6. **Stage 6: Maintain Snapshot**  
   Automatically update `snapshot.md` at the workspace root whenever new models, cubits, repositories, or routes are introduced or modified.

---

## 3. Project Architecture & Standards

### 3.1 Tech Stack Blueprint
- **Framework:** Flutter 3.x / Dart 3
- **State Management:** `flutter_bloc` (Cubit pattern preferred for synchronous/declarative UI states)
- **Video Engine:** `media_kit` + `media_kit_video` + `media_kit_libs_video` (embedded `libmpv`)
- **Hardware Acceleration:** Native `mediacodec` enabled for Amlogic S905X4 (MECOOL KM2 PLUS) & Android TV
- **Local Database:** `drift` (SQLite) with FTS5 Full-Text Search indexing
- **Network Client:** `dio` with custom retry & timeout interceptors
- **Navigation:** `go_router` (declarative URL & D-Pad back-stack handling)
- **Localization:** `flutter_localizations` + `intl` supporting Right-to-Left (RTL) Arabic & Left-to-Right (LTR) English

### 3.2 10-Foot Android TV & Remote Control Standards
- Every interactive element (channel card, movie poster, button) must be wrapped in `TvFocusable`.
- Focused state must trigger a scale animation (`1.0 -> 1.06`) and render an accent glow border (`#6366F1`).
- D-Pad Remote key mappings:
  - `Select / Enter`: Execute primary action / launch playback.
  - `Arrow Up / Down`: Channel zapping in full-screen player without overlay exit.
  - `Arrow Left / Right`: Seek -10s / +30s in VOD.
  - `Back / Escape`: Auto-close OSD overlays before triggering route navigation.
- Android Manifest must declare:
  - `<uses-feature android:name="android.software.leanback" android:required="false" />`
  - `<uses-feature android:name="android.hardware.touchscreen" android:required="false" />`
  - `android:usesCleartextTraffic="true"` (mandatory for HTTP IPTV streams)
  - Permissions: `INTERNET`, `ACCESS_NETWORK_STATE`, `WAKE_LOCK`

### 3.3 Large Playlist & Off-Thread Isolate Processing
- Raw M3U files (20,000 to 100,000 lines) must never be parsed on the main UI isolate.
- Ingestion must execute inside a background Dart Isolate (`compute`).
- Database writes into Drift must execute in batched transactions of 500 rows to eliminate UI jank and avoid Android TV ANRs.

### 3.4 Arabic RTL & Bidi Text Handling
- Stream titles often mix Arabic and English (e.g. `beIN SPORTS 1 HD - الدوري الإنجليزي`).
- Always wrap mixed text in explicit directional isolation (`Directionality(textDirection: TextDirection.rtl, ...)` or unicode bidi marks) to prevent inverted brackets, numbers, and dashes.

### 3.5 Cinema Dark Theme & Design Tokens
| Token Name | Color Value | Description |
| :--- | :--- | :--- |
| `background` | `#0B0C10` | Deep pitch OLED-black canvas |
| `surface` | `#14161D` | Card and modal container background |
| `surfaceHighlight`| `#202430` | Focused state background |
| `primary` | `#6366F1` | Electric Indigo for active TV focus border & glow |
| `secondary` | `#E50914` | Cinema Red for Live indicators and recording badges |
| `textPrimary` | `#F8FAFC` | High-contrast title and channel text |
| `textSecondary` | `#94A3B8` | Metadata (genres, runtimes, dates) |

### 3.6 Master Engineering Standard & Anti-Fragility Protocol
Every AI agent, engineer, and process contributing to NovaStream IPTV must strictly enforce the following four core engineering principles:

1. **Intellectual Honesty & Rigorous Critique (Zero Glazing):**
   - Never sugarcoat, gloss over, or defend flawed implementations.
   - Always evaluate solutions critically, proactively presenting both the **pros and cons**, failure modes, scalability limits, and real-world edge cases before proposing or writing code.

2. **Prohibition of Quick, Brittle Band-Aid Fixes:**
   - Quick "emergency patches" that merely suppress immediate bugs (such as hardcoded keyword blacklists, ad-hoc string strips, or brittle binary rejection gates) are strictly forbidden.
   - Every bug must be diagnosed to its root cause. Solutions must address the fundamental architectural defect rather than treating surface symptoms.

3. **Algorithmic & Data-Driven Standards Over Manual Hardcoding:**
   - Prefer mathematical algorithms (e.g., dynamic programming edit distances, logarithmic backoff, tokenization trees) and runtime API data hydration (e.g., querying source-of-truth metadata services) over static, manual lookup lists.
   - Systems must scale autonomously without requiring perpetual developer intervention or manual updates for every new edge case.

4. **Zero-Dead-End Resilience & Graceful Degradation:**
   - No user action or network failure may terminate in an unrecoverable, frozen, or empty state.
   - All high-level features must feature automatic recovery or accessible, user-driven fallback pathways (e.g., in-player rescue fallback from native hardware failures to web fallbacks).

---

## 4. 4 Strategic Implementation Milestones

All development work must map directly to these 4 milestones:

1. **Milestone 1: Foundations & Walking Skeleton Player (COMPLETE ✅)**
   - Dependencies, Android TV manifest flags, Cinema Dark theme tokens.
   - Core `TvFocusable` remote focus engine.
   - Hardware-accelerated `media_kit` playback verification (`WalkingSkeletonScreen`).
2. **Milestone 2: Off-Thread Ingestion & Persistence Engine (COMPLETE ✅)**
   - Dio network client with exponential retry.
   - `XtreamService` for authentication, categories, and stream URLs.
   - Background Isolate `M3UParser` for 50k+ items.
   - Drift (SQLite) schema with FTS5 search indexing & free starter channels list.
3. **Milestone 3: Cinema UI Hubs & 10-Foot Remote Experience (COMPLETE ✅)**
   - TV Remote dashboard (hero spotlight carousel, continue watching).
   - Live TV split-pane browser (Categories + Channel grid + instant player).
   - Movies & Series catalog with TMDB poster & metadata enrichment.
   - Production Player OSD (multi-audio switcher, RTL Arabic subtitles, channel zapping).
4. **Milestone 4: TV Hardening, Resilience & Production Build (COMPLETE ✅)**
   - Stream auto-recovery on network drops or token expiration.
   - D-Pad focus edge cases & back-stack hierarchy.
   - Zero analyzer warnings (`dart analyze`) & full unit test coverage (`flutter test`).
   - Release APK build & MECOOL KM2 PLUS sideloading verification.

---

## 5. Rule File Governance
- `.agents/rules/orchestrator.md` is the **single source of truth** for project governance.
- Redundant rule files (`AGENT.md`, `AGENTS.md`, `GEMINI.md`) are strictly prohibited in the workspace root.
