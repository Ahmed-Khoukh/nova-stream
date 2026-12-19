import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/core/database/app_database.dart';
import 'package:nova_iptv/core/models/parsed_stream_item.dart';
import 'package:nova_iptv/core/theme/app_theme.dart';
import 'package:nova_iptv/features/dashboard/logic/dashboard_cubit.dart';
import 'package:nova_iptv/features/dashboard/ui/dashboard_screen.dart';
import 'package:nova_iptv/features/live_tv/logic/live_tv_cubit.dart';
import 'package:nova_iptv/features/live_tv/ui/live_tv_screen.dart';
import 'package:nova_iptv/features/onboarding/domain/models/playlist_source.dart';
import 'package:nova_iptv/features/onboarding/domain/repositories/i_playlist_repository.dart';
import 'package:nova_iptv/features/onboarding/logic/auth_cubit.dart';
import 'package:nova_iptv/features/vod/data/models/tmdb_media_item.dart';
import 'package:nova_iptv/features/vod/data/sources/tmdb_service.dart';

class _FailingLoadDb extends AppDatabase {
  bool shouldFail = true;

  _FailingLoadDb() : super(NativeDatabase.memory());

  @override
  Future<List<String>> getCategoryNames(StreamType type) async {
    if (shouldFail) throw Exception('sqlite read error');
    return const [];
  }

  @override
  Future<StreamEntry?> getFirstStream(StreamType type) async {
    if (shouldFail) throw Exception('sqlite spotlight error');
    return null;
  }
}

class _FakeTmdb extends TmdbService {
  _FakeTmdb() : super(dio: Dio());

  @override
  Future<List<TmdbMediaItem>> getTrendingMovies() async => const [];
}

class _SwitchRepo implements IPlaylistRepository {
  final AppDatabase db;
  PlaylistSource? _active;

  _SwitchRepo(this.db);

  @override
  PlaylistSource? get activeSession => _active;

  @override
  Future<void> clearSession() async => _active = null;

  @override
  Future<PlaylistSource?> getSavedSession() async => _active;

  @override
  Future<PlaylistSource> loadFreeLegalDemo({void Function(String message)? onProgress}) async {
    await db.replaceCatalogPreservingUserState(const [
      ParsedStreamItem(
        id: 'demo_live',
        title: 'Demo News',
        streamUrl: 'http://demo.test/live.m3u8',
        categoryName: 'News',
        type: StreamType.live,
      ),
    ]);
    return _active = PlaylistSource(
      id: 'free_demo',
      name: 'Free International Feeds',
      type: PlaylistType.freeDemo,
      createdAt: DateTime(2026, 12, 16),
    );
  }

  @override
  Future<PlaylistSource> loginXtream({
    required String serverUrl,
    required String username,
    required String password,
    void Function(String message)? onProgress,
  }) async {
    await db.replaceCatalogPreservingUserState(const [
      ParsedStreamItem(
        id: 'xt_1_vod_99',
        title: 'Xtream Exclusive Movie',
        streamUrl: 'xtream://movie/99.mp4',
        categoryName: 'Xtream Cinema',
        type: StreamType.movie,
      ),
    ]);
    return _active = PlaylistSource(
      id: 'xtream_1',
      name: username,
      type: PlaylistType.xtream,
      serverUrl: serverUrl,
      username: username,
      password: password,
      createdAt: DateTime(2026, 12, 16),
    );
  }

  @override
  Future<PlaylistSource> ingestM3u({
    required String name,
    required String contentOrUrl,
    bool isUrl = true,
    void Function(String message)? onProgress,
  }) =>
      throw UnimplementedError();
}

Future<void> _flushDbAndPump(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pump();
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  testWidgets('DashboardScreen renders error banner with Retry and Edit-mode removal', (tester) async {
    late _FailingLoadDb failDb;
    late DashboardCubit failCubit;
    await tester.runAsync(() async {
      failDb = _FailingLoadDb();
      failCubit = DashboardCubit(database: failDb, tmdbService: _FakeTmdb());
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: DashboardScreen(cubit: failCubit),
      ),
    );
    await _flushDbAndPump(tester);

    expect(find.textContaining('Failed to load dashboard data'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    failDb.shouldFail = false;
    await tester.tap(find.text('Retry'));
    await _flushDbAndPump(tester);
    expect(find.textContaining('Failed to load dashboard data'), findsNothing);

    await tester.runAsync(() async {
      await failDb.upsertPlaybackPosition(
        id: 'tmdb_550',
        title: 'Fight Club',
        streamUrl: 'http://stream.test/fc.mp4',
        positionSeconds: 600,
        durationSeconds: 7200,
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await _flushDbAndPump(tester);

    expect(find.text('Continue Watching'), findsOneWidget);
    expect(find.text('Fight Club'), findsOneWidget);
    expect(find.byIcon(Icons.close), findsNothing);

    await tester.tap(find.text('Edit'));
    await tester.pump();
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('Remove'), findsOneWidget);

    await tester.tap(find.text('Fight Club'));
    await _flushDbAndPump(tester);
    expect(find.text('Fight Club'), findsNothing);

    await tester.runAsync(() async {
      await failCubit.close();
      await failDb.close();
    });
  });

  testWidgets('LiveTvScreen displays DB error with Retry and focusable Favorite star button', (tester) async {
    late _FailingLoadDb failDb;
    late LiveTvCubit failCubit;
    await tester.runAsync(() async {
      failDb = _FailingLoadDb();
      failCubit = LiveTvCubit(database: failDb);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: LiveTvScreen(cubit: failCubit),
      ),
    );
    await _flushDbAndPump(tester);

    expect(find.textContaining('Failed to load live categories'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    await tester.runAsync(() async {
      await failCubit.close();
      await failDb.close();
    });

    late AppDatabase db;
    late LiveTvCubit liveCubit;
    await tester.runAsync(() async {
      db = AppDatabase(NativeDatabase.memory());
      await db.replaceCatalogPreservingUserState(const [
        ParsedStreamItem(
          id: 'live_1',
          title: 'Al Jazeera',
          streamUrl: 'http://stream.test/aj.m3u8',
          categoryName: 'News',
          type: StreamType.live,
        ),
      ]);
      liveCubit = LiveTvCubit(database: db);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: LiveTvScreen(cubit: liveCubit),
      ),
    );
    await _flushDbAndPump(tester);

    expect(find.text('Al Jazeera'), findsWidgets);
    expect(find.byIcon(Icons.star_border), findsOneWidget);
    final starFinder = find.byIcon(Icons.star_border);
    expect(find.ancestor(of: starFinder, matching: find.byType(ExcludeFocus)), findsNothing);

    await tester.tap(starFinder);
    await _flushDbAndPump(tester);
    expect(find.byIcon(Icons.star), findsOneWidget);

    await tester.runAsync(() async {
      await liveCubit.close();
      await db.close();
    });
  });

  testWidgets('DashboardScreen reloads spotlight and updates playlist header when AuthCubit switches from Free Demo to Xtream',
      (tester) async {
    late AppDatabase db;
    late AuthCubit authCubit;
    late DashboardCubit dashCubit;
    await tester.runAsync(() async {
      db = AppDatabase(NativeDatabase.memory());
      final repo = _SwitchRepo(db);
      authCubit = AuthCubit(repository: repo);
      await authCubit.loadFreeDemo();
      dashCubit = DashboardCubit(database: db, tmdbService: _FakeTmdb());
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });

    await tester.pumpWidget(
      BlocProvider<AuthCubit>.value(
        value: authCubit,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: DashboardScreen(cubit: dashCubit),
        ),
      ),
    );
    await _flushDbAndPump(tester);

    expect(find.text('Free Demo'), findsOneWidget);
    expect(find.text('Demo News'), findsOneWidget);

    await tester.runAsync(() => authCubit.loginXtream(
          serverUrl: 'http://panel.test:8080',
          username: 'ahmed_vip',
          password: 'secret',
        ));
    await _flushDbAndPump(tester);

    expect(find.text('Xtream • ahmed_vip'), findsOneWidget);
    expect(find.text('Xtream Exclusive Movie'), findsOneWidget);

    // Narrow 320px screen width wraps Xtream header buttons cleanly without overflow.
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pump();
    expect(tester.takeException(), isNull);
    tester.view.resetPhysicalSize();

    // Xtream mode keeps TMDB Continue Watching visible and displays S/E badge for Xtream episodes.
    await tester.runAsync(() async {
      await db.upsertPlaybackPosition(
        id: 'tmdb_550',
        title: 'Fight Club',
        streamUrl: 'https://cdn.test/fc.mp4',
        positionSeconds: 400,
        durationSeconds: 7200,
      );
      await db.upsertPlaybackPosition(
        id: 'xt_1_series_501_s1_e2_ep_8801',
        title: 'Chernobyl',
        streamUrl: 'xtream://series/8801.mp4',
        streamType: 'xtream_episode',
        positionSeconds: 300,
        durationSeconds: 3600,
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await _flushDbAndPump(tester);
    await tester.scrollUntilVisible(
      find.text('Fight Club'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();

    expect(find.text('Fight Club'), findsOneWidget);
    expect(find.text('Chernobyl'), findsOneWidget);
    expect(find.text('S01 • E02'), findsOneWidget);

    await tester.runAsync(() async {
      await dashCubit.close();
      await authCubit.close();
      await db.close();
    });
  });
}
