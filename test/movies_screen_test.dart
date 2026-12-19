import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/core/database/app_database.dart';
import 'package:nova_iptv/core/models/parsed_stream_item.dart';
import 'package:nova_iptv/core/network/api_client.dart';
import 'package:nova_iptv/core/theme/app_theme.dart';
import 'package:nova_iptv/features/movies/logic/movies_cubit.dart';
import 'package:nova_iptv/features/movies/logic/movies_state.dart';
import 'package:nova_iptv/features/movies/ui/movies_screen.dart';
import 'package:nova_iptv/features/movies/ui/widgets/media_catalog_card.dart';
import 'package:nova_iptv/features/onboarding/data/sources/xtream_service.dart';
import 'package:nova_iptv/features/onboarding/domain/models/playlist_source.dart';
import 'package:nova_iptv/features/onboarding/domain/repositories/i_playlist_repository.dart';
import 'package:nova_iptv/features/onboarding/logic/auth_cubit.dart';
import 'package:nova_iptv/features/onboarding/logic/auth_state.dart';
import 'package:nova_iptv/features/vod/data/models/tmdb_media_item.dart';
import 'package:nova_iptv/features/vod/data/sources/tmdb_service.dart';

class _FakeTmdb extends TmdbService {
  _FakeTmdb() : super(dio: Dio());

  @override
  Future<List<TmdbMediaItem>> getTrendingMovies() async => const [
        TmdbMediaItem(
          id: 10,
          title: 'Demo Trending Movie',
          overview: 'Overview',
          rating: 8.1,
          releaseDate: '2025-01-01',
          isMovie: true,
        ),
      ];

  @override
  Future<List<TmdbMediaItem>> getTrendingTvSeries() async => const [
        TmdbMediaItem(
          id: 20,
          title: 'Demo Trending Series',
          overview: 'Overview',
          rating: 8.4,
          releaseDate: '2025-02-01',
          isMovie: false,
        ),
      ];
}

class _FakeAuthRepo implements IPlaylistRepository {
  final PlaylistSource? session;

  _FakeAuthRepo(this.session);

  @override
  PlaylistSource? get activeSession => session;

  @override
  Future<void> clearSession() async {}

  @override
  Future<PlaylistSource?> getSavedSession() async => session;

  @override
  Future<PlaylistSource> ingestM3u({
    required String name,
    required String contentOrUrl,
    bool isUrl = true,
    void Function(String message)? onProgress,
  }) =>
      throw UnimplementedError();

  @override
  Future<PlaylistSource> loadFreeLegalDemo({void Function(String message)? onProgress}) =>
      throw UnimplementedError();

  @override
  Future<PlaylistSource> loginXtream({
    required String serverUrl,
    required String username,
    required String password,
    void Function(String message)? onProgress,
  }) =>
      throw UnimplementedError();
}

class _FakeXtreamService extends XtreamService {
  bool shouldFail = true;

  _FakeXtreamService() : super(apiClient: ApiClient(customDio: Dio()));

  @override
  Future<Map<int, List<XtreamEpisode>>> getSeriesInfo({
    required String serverUrl,
    required String username,
    required String password,
    required String seriesId,
  }) async {
    if (shouldFail) {
      throw Exception('panel timeout');
    }
    return {
      1: const [
        XtreamEpisode(id: '900', episodeNum: 1, title: 'Pilot', containerExtension: 'mp4'),
      ],
    };
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  testWidgets('MoviesScreen paginates IPTV items past 100 and updates series hint/empty copy', (tester) async {
    late AppDatabase db;
    late MoviesCubit cubit;
    await tester.runAsync(() async {
      db = AppDatabase(NativeDatabase.memory());
      final items = List.generate(
        130,
        (i) => ParsedStreamItem(
          id: 'xt_abc12345_vod_${i.toString().padLeft(3, '0')}',
          title: 'Movie ${i.toString().padLeft(3, '0')}',
          streamUrl: 'xtream://movie/$i.mp4',
          categoryName: 'Cinema',
          type: StreamType.movie,
        ),
      );
      await db.replaceCatalogPreservingUserState(items);
      cubit = MoviesCubit(tmdbService: _FakeTmdb(), database: db, initialTab: MoviesTab.iptv);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });

    expect(cubit.state.iptvMovies.length, 100);
    expect(cubit.state.hasMoreIptv, isTrue);

    await tester.runAsync(() async {
      await cubit.loadMoreIptv();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    expect(cubit.state.iptvMovies.length, 130);
    expect(cubit.state.hasMoreIptv, isFalse);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: MoviesScreen(cubit: cubit),
      ),
    );
    await tester.pump();
    expect(find.text('Search IPTV movies...'), findsOneWidget);

    await tester.tap(find.text('📺 IPTV Series'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();

    expect(find.text('Search IPTV series...'), findsOneWidget);
    expect(find.textContaining('No series found in your IPTV playlist.'), findsOneWidget);

    await tester.runAsync(() async {
      await cubit.close();
      await db.close();
    });
  });

  testWidgets('Xtream series dialog renders Retry on error and avoids overflow on short viewports', (tester) async {
    late AppDatabase db;
    late MoviesCubit cubit;
    final xtreamSession = PlaylistSource(
      id: 'xt_1',
      name: 'alice',
      type: PlaylistType.xtream,
      serverUrl: 'http://panel.test:8080',
      username: 'alice',
      password: 'secret',
      createdAt: DateTime(2026, 12, 17),
    );
    final authCubit = AuthCubit(repository: _FakeAuthRepo(xtreamSession))
      ..emit(AuthSuccess(xtreamSession));
    final fakeXtream = _FakeXtreamService();

    await tester.runAsync(() async {
      db = AppDatabase(NativeDatabase.memory());
      await db.replaceCatalogPreservingUserState(const [
        ParsedStreamItem(
          id: 'xt_abc12345_series_42',
          title: 'Dark',
          streamUrl: 'xtream://series_info/42',
          categoryName: 'Sci-Fi',
          type: StreamType.series,
        ),
      ]);
      cubit = MoviesCubit(tmdbService: _FakeTmdb(), database: db, initialTab: MoviesTab.iptv);
      cubit.selectIptvContentType(StreamType.series);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });

    await tester.pumpWidget(
      BlocProvider<AuthCubit>.value(
        value: authCubit,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: MoviesScreen(cubit: cubit, xtreamService: fakeXtream),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();

    // Verify dialog does not overflow even on a short 640x340 viewport.
    tester.view.physicalSize = const Size(640, 340);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pump();

    expect(find.textContaining('Failed to load episodes:'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    fakeXtream.shouldFail = false;
    await tester.ensureVisible(find.text('Retry'));
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Season 1'), findsOneWidget);
    expect(find.text('E01 • Pilot'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.runAsync(() async {
      await cubit.close();
      await authCubit.close();
      await db.close();
    });
  });

  testWidgets('MediaCatalogCard hides 0.0 rating and falls back to subtitle', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Row(
            children: [
              SizedBox(
                width: 180,
                height: 280,
                child: MediaCatalogCard(
                  title: 'Unrated Show',
                  subtitle: 'Arabic Drama',
                  rating: 0.0,
                  onPressed: () {},
                ),
              ),
              SizedBox(
                width: 180,
                height: 280,
                child: MediaCatalogCard(
                  title: 'Rated Show',
                  subtitle: 'Action',
                  rating: 8.2,
                  onPressed: () {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('0.0'), findsNothing);
    expect(find.text('Arabic Drama'), findsOneWidget);
    expect(find.text('8.2'), findsOneWidget);
    expect(find.text('Action'), findsNothing);
  });

  testWidgets('Free Demo mobile hides IPTV Library tab and shows 3 TMDB tabs', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final demoSession = PlaylistSource(
      id: 'free_demo',
      name: 'Free International Feeds',
      type: PlaylistType.freeDemo,
      createdAt: DateTime(2026, 12, 18),
    );
    final authCubit = AuthCubit(repository: _FakeAuthRepo(demoSession))
      ..emit(AuthSuccess(demoSession));

    late AppDatabase db;
    late MoviesCubit cubit;
    await tester.runAsync(() async {
      db = AppDatabase(NativeDatabase.memory());
      cubit = MoviesCubit(tmdbService: _FakeTmdb(), database: db, initialTab: MoviesTab.movies);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });

    await tester.pumpWidget(
      BlocProvider<AuthCubit>.value(
        value: authCubit,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: MoviesScreen(cubit: cubit),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('🔥 Movies'), findsOneWidget);
    expect(find.text('📺 TV Series'), findsOneWidget);
    expect(find.text('🇹🇷 مسلسلات تركية'), findsOneWidget);
    expect(find.text('📂 IPTV Library'), findsNothing);
    expect(find.text('📂 My IPTV'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.runAsync(() async {
      await cubit.close();
      await authCubit.close();
      await db.close();
    });
  });

  testWidgets('Xtream mobile shows My IPTV / Free Cinema switcher and reveals TMDB tabs', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final xtreamSession = PlaylistSource(
      id: 'xt_1',
      name: 'alice',
      type: PlaylistType.xtream,
      serverUrl: 'http://panel.test:8080',
      username: 'alice',
      password: 'secret',
      createdAt: DateTime(2026, 12, 18),
    );
    final authCubit = AuthCubit(repository: _FakeAuthRepo(xtreamSession))
      ..emit(AuthSuccess(xtreamSession));

    late AppDatabase db;
    late MoviesCubit cubit;
    await tester.runAsync(() async {
      db = AppDatabase(NativeDatabase.memory());
      cubit = MoviesCubit(tmdbService: _FakeTmdb(), database: db, initialTab: MoviesTab.iptv);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });

    await tester.pumpWidget(
      BlocProvider<AuthCubit>.value(
        value: authCubit,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: MoviesScreen(cubit: cubit),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('📂 My IPTV'), findsOneWidget);
    expect(find.text('🎬 Free Cinema'), findsOneWidget);
    expect(find.text('🎬 IPTV Movies'), findsOneWidget);
    expect(find.text('🔥 Movies'), findsNothing);

    await tester.tap(find.text('🎬 Free Cinema'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();

    expect(find.text('🔥 Movies'), findsOneWidget);
    expect(find.text('📺 TV Series'), findsOneWidget);
    expect(find.text('🇹🇷 مسلسلات تركية'), findsOneWidget);
    expect(find.text('📂 IPTV Library'), findsNothing);

    await tester.tap(find.text('📺 TV Series'));
    await tester.pump();
    await tester.tap(find.text('🎬 Free Cinema'));
    await tester.pump();
    expect(cubit.state.selectedTab, MoviesTab.tvSeries);

    expect(tester.takeException(), isNull);

    await tester.runAsync(() async {
      await cubit.close();
      await authCubit.close();
      await db.close();
    });
  });
}
