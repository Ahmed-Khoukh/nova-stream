# NovaStream IPTV — 10-Foot TV UI Audit & Recommendations

## Honest Verdict

**It is usable and clean on a TV, but right now it feels like a responsive tablet/web app adapted for a remote — not a true 10-foot TV app.**

You do **not** need to throw away the UI or start from scratch. The core visual foundation (OLED dark theme, Electric Indigo focus glow, `1.06x` focus scale, 3-pane Live TV split screen) is solid. What it needs is **TV-specific layout ergonomics** — mainly reclaiming vertical space on 16:9 screens, fixing text sizes for 3-meter viewing, and removing mobile-style stacked headers.

---

## What Already Works Well on TV

- **Color & Focus Feedback:** The `#0B0C10` canvas, `#6366F1` glow border, and `1.06x` scale in [`TvFocusable`](../lib/core/widgets/tv_focusable.dart) read cleanly from across a living room.
- **3-Pane Live TV Layout:** [`LiveTvScreen`](../lib/features/live_tv/ui/live_tv_screen.dart) (Categories → Channels → Live Preview) is already the right TV pattern (similar to TiviMate).
- **Remote Input:** [`TvTextField`](../lib/core/widgets/tv_focusable.dart) and the two-state player OSD solve the hardest Flutter-on-TV D-Pad problems.

---

## Where It Breaks Down on a 16:9 TV (`960×540dp`)

Most Android TV boxes (including MECOOL KM2 PLUS at 1080p) render Flutter at **`960×540` logical pixels** (2.0x scale). At `540dp` of total height, four things hurt the TV experience:

1. **Too much stacked header chrome in `MoviesScreen`**
   - In Xtream/IPTV mode, [`MoviesScreen`](../lib/features/movies/ui/movies_screen.dart) stacks **5 horizontal bars** on top of the grid: `AppBar` + 4 main tabs + Search bar + Movies/Series sub-tabs + Category chips.
   - That consumes **~240–260dp** — nearly **half the TV screen height** — leaving barely one row of movie posters visible.
   - The `AppBar` back button (`TvBackButton`) is also unnecessary on TV (remotes have a physical Back button) and becomes an extra focus stop.

2. **Text is sized for a phone, not 10 feet away**
   - Card titles are `13px`, ratings/years are `11px` ([`MediaCatalogCard`](../lib/features/movies/ui/widgets/media_catalog_card.dart)), Dashboard playlist labels are `12px`, and Live TV channels are `14px`.
   - From 2.5–3 meters on a 43–55" TV, anything under `14sp` strains the eyes. TV standards (Google TV / Leanback) use **14–15sp minimum for metadata**, **16–18sp for card/channel titles**, and **24–32sp for section headers**.

3. **Missing TV Overscan Safe Margins & Tight Card Ratios**
   - [`DashboardScreen`](../lib/features/dashboard/ui/dashboard_screen.dart) uses `horizontal: 24, vertical: 16` and [`MoviesScreen`](../lib/features/movies/ui/movies_screen.dart) uses `horizontal: 20`. Android TV recommends **~5% overscan safe padding** (`48dp` left/right, `27dp` top/bottom) so focus glows and edges aren't clipped by TV bezels/overscan.
   - **Poster ratio (`0.65` ≈ 2:3)** in [`MoviesScreen`](../lib/features/movies/ui/movies_screen.dart) is the right movie-poster ratio, but **5 columns at 900dp** makes each card narrow and tall. On TV, **5–6 cards in horizontal rows** or **5 columns with compact top chrome** feels much better.
   - **Hero Spotlight** ([`dashboard_screen.dart`](../lib/features/dashboard/ui/dashboard_screen.dart)) is a small `190dp` box with a tiny `130×180` poster on the right instead of a **16:9 full-bleed backdrop** (taking ~45–50% of the screen with a dark left gradient scrim and title/Watch button on the left).

4. **Hub-and-Spoke Navigation Costs Extra Remote Clicks**
   - To move from **Live TV → Movies → Search → Switch Playlist**, the user has to press Back to Dashboard every time.
   - On TV, a **collapsible Left Navigation Rail** (Home, Live TV, Movies, Series, Search, Account/Settings) lets you press Left from anywhere to jump between hubs in one click — and replaces all those stacked top bars.

---

## Recommendation: Targeted Polish vs. TV Redesign

| Option | Effort | What Changes | Best If… |
| :--- | :--- | :--- | :--- |
| **A. Targeted TV Tuning** | Small | Keep current screens; add TV breakpoint (`>= 840dp` or `isTv`) with `48dp/27dp` overscan padding, hide `AppBar` on TV, collapse `MoviesScreen` tabs + search into a single compact top bar, bump card/list fonts by +2–3sp, and fix the 10-foot focus issues from the audit. | You want it comfortable on your MECOOL KM2 PLUS quickly without changing routing. |
| **B. True 10-Foot TV Shell** | Medium | Add a persistent **Left Navigation Rail** on wide/TV screens (`Home`, `Live TV`, `Movies`, `Series`, `Search`, `Playlist`), upgrade Dashboard Hero to a **16:9 full-bleed backdrop**, move IPTV categories in `MoviesScreen` to a left rail (just like `LiveTvScreen`), and keep the current stacked layout for mobile (`< 700dp`). | You want a Netflix / Plex / TiviMate-grade living-room experience. |
