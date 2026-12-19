import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nova_iptv/core/di/service_locator.dart';
import 'package:nova_iptv/features/movies/ui/widgets/movie_detail_dialog.dart';
import 'package:nova_iptv/features/movies/ui/widgets/tv_series_detail_dialog.dart';
import 'package:nova_iptv/features/vod/data/models/tmdb_media_item.dart';
import 'package:nova_iptv/features/vod/data/sources/stream_racer_service.dart';
import 'package:nova_iptv/features/vod/data/sources/tmdb_service.dart';
import 'package:nova_iptv/features/vod/data/sources/torrserver_stream_provider.dart';
import 'package:nova_iptv/features/vod/domain/models/stream_source.dart';
import 'package:nova_iptv/features/vod/logic/stream_playback_launcher.dart';

class _FakeStreamRacerService extends StreamRacerService {
  _FakeStreamRacerService() : super(providers: const []);

  @override
  Future<StreamSource?> race({
    required int tmdbId,
    required String title,
    required bool isTv,
    int? season,
    int? episode,
    int? year,
    int? expectedRuntimeMinutes,
    bool isShortFilm = false,
    String? originalLanguage,
    Duration qualityWindow = const Duration(milliseconds: 500),
    Duration timeout = const Duration(seconds: 10),
    Set<String> excludeProviderIds = const {},
    CancelToken? cancelToken,
  }) async {
    return const StreamSource(
      url: 'https://cdn.example.com/movie.m3u8',
      serverName: 'FastCDN',
      quality: '1080p',
    );
  }
}

class _FakeTorrServerStreamProvider extends TorrServerStreamProvider {
  final List<String> removedHashes = [];

  @override
  Future<StreamSource?> resolve({
    required int tmdbId,
    required String title,
    required bool isTv,
    int? season,
    int? episode,
    int? year,
    int? expectedRuntimeMinutes,
    bool isShortFilm = false,
    String? originalLanguage,
    CancelToken? cancelToken,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    return const StreamSource(
      url: 'http://127.0.0.1:8090/stream?link=deadbeef1234567890&index=1&play',
      serverName: 'TorrServer',
      quality: '1080p',
    );
  }

  @override
  Future<void> removeTorrent(String activeHash) async {
    removedHashes.add(activeHash);
  }
}

class FakeTmdbService extends TmdbService {
  @override
  Future<int> getTvShowSeasonCount(int tvId) async => 1;

  @override
  Future<List<TmdbEpisode>> getTvSeasonEpisodes(int tvId, int seasonNumber) async => [
    const TmdbEpisode(
      id: 101,
      episodeNumber: 4,
      seasonNumber: 1,
      name: 'Episode 4',
      overview: 'Fourth episode drama.',
      rating: 8.5,
    ),
  ];
}

void main() {
  setUpAll(() {
    ServiceLocator.instance.init();
  });

  Widget buildTestApp(Widget child) {
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(body: child),
        ),
        GoRoute(
          path: '/player',
          builder: (context, state) => const Scaffold(body: Text('PlayerScreenMock')),
        ),
        GoRoute(
          path: '/cinema-player',
          builder: (context, state) => const Scaffold(body: Text('CinemaPlayerScreenMock')),
        ),
      ],
    );

    return MaterialApp.router(
      routerConfig: router,
    );
  }

  group('StreamPlaybackLauncher Tests', () {
    testWidgets('dismisses gracefully when title is empty', (tester) async {
      await tester.pumpWidget(
        buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () {
                  StreamPlaybackLauncher.launch(
                    context: context,
                    tmdbId: 0,
                    title: '',
                    isTv: false,
                  );
                },
                child: const Text('Launch Empty'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Launch Empty'));
      await tester.pump();

      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('displays localized searching dialog for Arabic media and dismisses cleanly', (tester) async {
      await tester.pumpWidget(
        buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () {
                  StreamPlaybackLauncher.launch(
                    context: context,
                    tmdbId: 100,
                    title: 'ولاد رزق',
                    isTv: false,
                  );
                },
                child: const Text('Launch Arabic'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Launch Arabic'));
      await tester.pump();

      // Verify progress dialog is presented with Arabic heading
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('جاري تجهيز: ولاد رزق'), findsOneWidget);

      // Dismiss dialog
      final navigator = Navigator.of(tester.element(find.byType(AlertDialog)));
      navigator.pop();
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('displays English dialog with season and episode for Western TV series', (tester) async {
      await tester.pumpWidget(
        buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () {
                  StreamPlaybackLauncher.launch(
                    context: context,
                    tmdbId: 200,
                    title: 'Breaking Bad',
                    isTv: true,
                    season: 2,
                    episode: 5,
                  );
                },
                child: const Text('Launch Series'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Launch Series'));
      await tester.pump();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('Searching Fast Stream: Breaking Bad (S2 E5)'), findsOneWidget);

      // Dismiss dialog
      final navigator = Navigator.of(tester.element(find.byType(AlertDialog)));
      navigator.pop();
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('user dismissal cancels search token and does not push cinema-player', (tester) async {
      await tester.pumpWidget(
        buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () {
                  StreamPlaybackLauncher.launch(
                    context: context,
                    tmdbId: 300,
                    title: 'Test Dismissal',
                    isTv: false,
                  );
                },
                child: const Text('Launch User Dismiss'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Launch User Dismiss'));
      await tester.pump();

      expect(find.byType(AlertDialog), findsOneWidget);

      // User dismisses dialog manually via back navigation / pop
      final dialogNavigator = Navigator.of(tester.element(find.byType(AlertDialog)));
      dialogNavigator.pop();
      await tester.pumpAndSettle();

      // Verify that after user dismissal, CinemaPlayerScreenMock was NOT pushed
      expect(find.text('CinemaPlayerScreenMock'), findsNothing);
    });

    testWidgets('MovieDetailDialog pops with PlayMediaRequest and launches searching dialog', (tester) async {
      const testMovie = TmdbMediaItem(
        id: 1507696,
        title: 'Apocalypse Z: New World',
        overview: 'A post-apocalyptic survival movie.',
        rating: 7.2,
        releaseDate: '2024-10-31',
        isMovie: true,
      );

      await tester.pumpWidget(
        buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () => MovieDetailDialog.show(context, testMovie),
                child: const Text('Open Movie Dialog'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Open Movie Dialog'));
      await tester.pumpAndSettle();

      // Verify MovieDetailDialog is on screen
      expect(find.text('Apocalypse Z: New World'), findsOneWidget);
      expect(find.text('Watch Free (1080p)'), findsOneWidget);

      // Tap Watch Free
      await tester.tap(find.text('Watch Free (1080p)'));
      await tester.pump();

      // MovieDetailDialog should pop and searching dialog should appear immediately
      expect(find.text('Searching Fast Stream: Apocalypse Z: New World...'), findsOneWidget);

      // Cleanly dismiss searching dialog
      final navigator = Navigator.of(tester.element(find.byType(AlertDialog)));
      navigator.pop();
      await tester.pumpAndSettle();
    });

    testWidgets('TvSeriesDetailDialog pops with PlayMediaRequest when episode is tapped and launches searching dialog', (tester) async {
      const testSeries = TmdbMediaItem(
        id: 219290,
        title: 'Kan Çiçekleri',
        originalTitle: 'Kan Çiçekleri',
        overview: 'Turkish drama series.',
        rating: 8.0,
        releaseDate: '2022-12-05',
        isMovie: false,
        originalLanguage: 'tr',
      );

      final fakeTmdb = FakeTmdbService();

      await tester.pumpWidget(
        buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () => TvSeriesDetailDialog.show(
                  context,
                  testSeries,
                  tmdbService: fakeTmdb,
                ),
                child: const Text('Open Series Dialog'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Open Series Dialog'));
      await tester.pumpAndSettle();

      // Verify episode 4 is listed
      expect(find.text('E4'), findsOneWidget);
      expect(find.text('Episode 4'), findsOneWidget);

      // Tap Episode 4
      await tester.tap(find.text('Episode 4'));
      await tester.pump();

      // TvSeriesDetailDialog should pop and Turkish searching dialog should appear
      expect(find.textContaining('جاري تجهيز: Kan Çiçekleri (الحلقة 4)...'), findsOneWidget);

      // Cleanly dismiss searching dialog
      final navigator = Navigator.of(tester.element(find.byType(AlertDialog)));
      navigator.pop();
      await tester.pumpAndSettle();
    });

    testWidgets('identifies Turkish drama by originalLanguage or originalTitle and uses Arabic dialog without Western fallback', (tester) async {
      await tester.pumpWidget(
        buildTestApp(
          Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () {
                  StreamPlaybackLauncher.launch(
                    context: context,
                    tmdbId: 247885,
                    title: 'Far Away',
                    originalTitle: 'Uzak Şehir',
                    isTv: true,
                    season: 1,
                    episode: 1,
                    originalLanguage: 'tr',
                  );
                },
                child: const Text('Launch Far Away'),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Launch Far Away'));
      await tester.pump();

      // Should identify as Turkish/Arabic and show Arabic loading dialog, not English Western dialog
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('جاري تجهيز: Far Away (الحلقة 1)...'), findsOneWidget);

      final navigator = Navigator.of(tester.element(find.byType(AlertDialog)));
      navigator.pop();
      await tester.pumpAndSettle();
    });

    test('removes slower TorrServer torrent when Tier 1 wins race', () async {
      final torrProvider = _FakeTorrServerStreamProvider();
      final result = await StreamPlaybackLauncher.raceGlobalNativeStreamForTest(
        tmdbId: 550,
        title: 'Fight Club',
        isTv: false,
        raceTimeout: const Duration(seconds: 2),
        cancelToken: CancelToken(),
        racerService: _FakeStreamRacerService(),
        torrProvider: torrProvider,
      );

      expect(result?.url, 'https://cdn.example.com/movie.m3u8');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(torrProvider.removedHashes, ['deadbeef1234567890']);
    });
  });
}
