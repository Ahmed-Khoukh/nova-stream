import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/core/theme/app_theme.dart';
import 'package:nova_iptv/core/widgets/tv_focusable.dart';
import 'package:nova_iptv/features/vod/ui/cinema_player_screen.dart';

void main() {
  testWidgets('CinemaPlayerScreen renders title, HUD buttons, and server chips',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: const CinemaPlayerScreen(
          tmdbId: 550,
          title: 'Fight Club',
          isTv: false,
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Verify Title
    expect(find.text('Fight Club'), findsOneWidget);
    expect(find.text('Feature Film'), findsOneWidget);

    // Verify HUD Quick Controls
    expect(find.text('-10s'), findsOneWidget);
    expect(find.text('Play/Pause'), findsOneWidget);
    expect(find.text('+10s'), findsOneWidget);
    expect(find.text('Skip Ad'), findsOneWidget);

    // Verify Server Switcher Chips
    expect(find.text('MultiEmbed VIP'), findsWidgets);
    expect(find.text('VidLink FastCDN'), findsWidgets);
    expect(find.text('AnyEmbed Cinema'), findsWidgets);
  });

  testWidgets('CinemaPlayerScreen renders TV series episode title properly',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: const CinemaPlayerScreen(
          tmdbId: 1399,
          title: 'Game of Thrones',
          isTv: true,
          season: 1,
          episode: 1,
          episodeTitle: 'Winter Is Coming',
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Game of Thrones'), findsOneWidget);
    expect(find.text('Season 1 • Episode 1 - Winter Is Coming'), findsOneWidget);
  });

  test('CinemaPlayerScreen.isHostAllowed permits streaming providers and blocks hijacks', () {
    // MultiEmbed & StreamingNow Form Submissions
    expect(CinemaPlayerScreen.isHostAllowed('https://multiembed.mov/?video_id=1399&tmdb=1'), isTrue);
    expect(CinemaPlayerScreen.isHostAllowed('https://streamingnow.mov/?play=encoded_hash'), isTrue);
    expect(CinemaPlayerScreen.isHostAllowed('https://sub.streamingnow.mov/?play=xyz'), isTrue);

    // VidLink & Embed Providers
    expect(CinemaPlayerScreen.isHostAllowed('https://vidlink.pro/tv/1399/1/1'), isTrue);
    expect(CinemaPlayerScreen.isHostAllowed('https://anyembed.xyz/embed/tmdb-tv-1399-1-1'), isTrue);
    expect(CinemaPlayerScreen.isHostAllowed('https://embed.su/embed/tv/1399/1/1'), isTrue);

    // Direct Media Streams
    expect(CinemaPlayerScreen.isHostAllowed('https://cdn.example.com/hls/master.m3u8'), isTrue);
    expect(CinemaPlayerScreen.isHostAllowed('https://cdn.example.com/video.mp4?token=123'), isTrue);

    // Special Schemes & Hijack URLs
    expect(CinemaPlayerScreen.isHostAllowed('about:blank'), isTrue);
    expect(CinemaPlayerScreen.isHostAllowed('data:text/html,<script>alert(1)</script>'), isFalse);
    expect(CinemaPlayerScreen.isHostAllowed('https://evil-ads.com/go?file=x.mp4'), isFalse);

    // Hijacks & Unauthorized Redirect Domains
    expect(CinemaPlayerScreen.isHostAllowed('https://google.com'), isFalse);
    expect(CinemaPlayerScreen.isHostAllowed('https://vastlyra.com/redirect'), isFalse);
    expect(CinemaPlayerScreen.isHostAllowed('https://malicious-ads.net/track'), isFalse);
  });

  testWidgets('CinemaPlayerScreen Escape/Back dismisses OSD before popping route',
      (WidgetTester tester) async {
    bool didPop = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Navigator(
          onDidRemovePage: (page) {
            didPop = true;
          },
          pages: const [
            MaterialPage(child: Scaffold(body: Text('Base Route'))),
            MaterialPage(
              child: CinemaPlayerScreen(
                tmdbId: 550,
                title: 'Fight Club',
                isTv: false,
              ),
            ),
          ],
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Initially OSD is visible (_showOsd = true)
    // Send Escape (Back button on TV remote)
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 300));

    // Route should NOT have popped, but OSD dismissed
    expect(didPop, isFalse);

    // Send Escape again when OSD is hidden -> Route pops
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 300));
    expect(didPop, isTrue);
  });

  testWidgets('CinemaPlayerScreen on-screen Back button pops route while OSD is visible',
      (WidgetTester tester) async {
    bool didPop = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Navigator(
          onDidRemovePage: (page) {
            didPop = true;
          },
          pages: const [
            MaterialPage(child: Scaffold(body: Text('Base Route'))),
            MaterialPage(
              child: CinemaPlayerScreen(
                tmdbId: 550,
                title: 'Fight Club',
                isTv: false,
              ),
            ),
          ],
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(find.byType(TvBackButton));
    await tester.pump(const Duration(milliseconds: 300));

    expect(didPop, isTrue);
  });
}
