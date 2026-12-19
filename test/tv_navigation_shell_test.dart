import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nova_iptv/app/tv_navigation_shell.dart';
import 'package:nova_iptv/core/database/app_database.dart';
import 'package:nova_iptv/core/models/parsed_stream_item.dart';
import 'package:nova_iptv/core/theme/app_theme.dart';
import 'package:nova_iptv/core/widgets/tv_focusable.dart';
import 'package:nova_iptv/features/dashboard/logic/dashboard_cubit.dart';
import 'package:nova_iptv/features/dashboard/ui/dashboard_screen.dart';
import 'package:nova_iptv/features/live_tv/logic/live_tv_cubit.dart';
import 'package:nova_iptv/features/live_tv/ui/live_tv_screen.dart';
import 'package:nova_iptv/features/movies/logic/movies_cubit.dart';
import 'package:nova_iptv/features/movies/logic/movies_state.dart';
import 'package:nova_iptv/features/movies/ui/movies_screen.dart';
import 'package:nova_iptv/features/onboarding/domain/models/playlist_source.dart';
import 'package:nova_iptv/features/onboarding/domain/repositories/i_playlist_repository.dart';
import 'package:nova_iptv/features/onboarding/logic/auth_cubit.dart';
import 'package:nova_iptv/features/onboarding/logic/auth_state.dart';
import 'package:nova_iptv/features/vod/data/models/tmdb_media_item.dart';
import 'package:nova_iptv/features/vod/data/sources/tmdb_service.dart';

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

class _FakeTmdb extends TmdbService {
  _FakeTmdb() : super(dio: Dio());

  @override
  Future<List<TmdbMediaItem>> getTrendingMovies() async => const [
        TmdbMediaItem(
          id: 101,
          title: 'Inception',
          overview: 'Heist in dreams',
          rating: 8.8,
          releaseDate: '2010-07-16',
          isMovie: true,
        ),
      ];
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  GoRouter buildTestRouter(AppDatabase db) {
    return GoRouter(
      initialLocation: '/live',
      routes: [
        ShellRoute(
          builder: (context, state, child) => TvNavigationShell(
            location: state.uri.toString(),
            child: child,
          ),
          routes: [
            GoRoute(
              path: '/dashboard',
              builder: (context, state) => Scaffold(
                body: Center(
                  child: TvFocusable(
                    autofocus: true,
                    onPressed: () {},
                    child: const Text('Dashboard Stub'),
                  ),
                ),
              ),
            ),
            GoRoute(
              path: '/live',
              builder: (context, state) => LiveTvScreen(cubit: LiveTvCubit(database: db)),
            ),
            GoRoute(
              path: '/movies',
              builder: (context, state) {
                final tab = state.uri.queryParameters['tab'];
                final isFree = tab == 'free';
                return MoviesScreen(
                  key: ValueKey(state.uri.toString()),
                  initialTabParam: tab,
                  cubit: MoviesCubit(
                    tmdbService: _FakeTmdb(),
                    database: db,
                    initialTab: isFree ? MoviesTab.movies : MoviesTab.iptv,
                    initialIptvContentType: tab == 'series' ? StreamType.series : StreamType.movie,
                  ),
                );
              },
            ),
          ],
        ),
      ],
    );
  }

  testWidgets('TvNavigationShell shows left rail and hides AppBar on wide TV viewports (1280x720)', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late AppDatabase db;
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
        ParsedStreamItem(
          id: 'vod_1',
          title: 'Interstellar',
          streamUrl: 'http://stream.test/interstellar.mp4',
          categoryName: 'Sci-Fi',
          type: StreamType.movie,
        ),
        ParsedStreamItem(
          id: 'ser_1',
          title: 'Dark',
          streamUrl: 'xtream://series_info/42',
          categoryName: 'Mystery',
          type: StreamType.series,
        ),
      ]);
    });

    final router = buildTestRouter(db);
    await tester.pumpWidget(
      MaterialApp.router(
        theme: AppTheme.darkTheme,
        routerConfig: router,
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();

    expect(find.byType(AppBar), findsNothing);
    expect(find.byIcon(Icons.home_rounded), findsOneWidget);
    expect(find.byIcon(Icons.movie_rounded), findsOneWidget);
    expect(find.byIcon(Icons.tv_rounded), findsOneWidget);

    await tester.tap(find.byIcon(Icons.tv_rounded));
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();

    expect(find.byType(AppBar), findsNothing);
    expect(find.text('Series'), findsWidgets);
    expect(find.text('Mystery'), findsWidgets);
    expect(find.text('Dark'), findsOneWidget);
    expect(find.text('🇹🇷 مسلسلات تركية'), findsNothing);
    expect(find.text('🎬 IPTV Movies'), findsNothing);
    expect(find.text('📺 IPTV Series'), findsNothing);

    final beforeWidth = tester.getSize(find.byType(MoviesScreen)).width;
    await tester.tap(find.byIcon(Icons.movie_rounded));
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(tester.getSize(find.byType(MoviesScreen)).width, equals(beforeWidth));
    expect(find.text('Movies'), findsWidgets);
    expect(find.text('Interstellar'), findsOneWidget);

    // Pressing Back while search TextField is active closes keyboard without leaving MoviesScreen.
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(MoviesScreen), findsOneWidget);
    expect(find.text('Dashboard Stub'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.runAsync(() => db.close());
  });

  testWidgets('TvNavigationShell hides left rail and keeps mobile AppBar on narrow screens (400x800)', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late AppDatabase db;
    await tester.runAsync(() async {
      db = AppDatabase(NativeDatabase.memory());
    });

    final router = buildTestRouter(db);
    await tester.pumpWidget(
      MaterialApp.router(
        theme: AppTheme.darkTheme,
        routerConfig: router,
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();

    expect(find.byType(AppBar), findsOneWidget);
    expect(find.byIcon(Icons.home_rounded), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.runAsync(() => db.close());
  });

  testWidgets('DashboardScreen renders wide 16:9 hero spotlight at 1280x720 without overflow', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late AppDatabase db;
    late DashboardCubit dashCubit;
    await tester.runAsync(() async {
      db = AppDatabase(NativeDatabase.memory());
      await db.replaceCatalogPreservingUserState(const [
        ParsedStreamItem(
          id: 'vod_1',
          title: 'Interstellar',
          streamUrl: 'http://stream.test/interstellar.mp4',
          categoryName: 'Sci-Fi',
          type: StreamType.movie,
        ),
      ]);
      dashCubit = DashboardCubit(database: db, tmdbService: _FakeTmdb());
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: TvNavigationShell(
          location: '/dashboard',
          child: DashboardScreen(cubit: dashCubit),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();

    expect(find.text('FEATURED SPOTLIGHT'), findsOneWidget);
    expect(find.text('Interstellar'), findsOneWidget);
    expect(find.text('Watch Now'), findsOneWidget);
    expect(find.text('Explore Hubs'), findsNothing);
    expect(find.text('Switch Playlist'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.runAsync(() async {
      await dashCubit.close();
      await db.close();
    });
  });

  testWidgets('D-Pad Left from ShellRoute content focuses/expands rail and Right returns to content', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late AppDatabase db;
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
    });

    final router = buildTestRouter(db);
    await tester.pumpWidget(
      MaterialApp.router(
        theme: AppTheme.darkTheme,
        routerConfig: router,
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();

    // Initially rail is collapsed (labels hidden).
    expect(find.text('Home'), findsNothing);

    // Move left from middle channel list into left categories pane (still inside content).
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsNothing);

    // Move left past leftmost category pane -> escapes ShellRoute FocusScope and expands rail.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Playlist'), findsOneWidget);

    // Move right from rail -> returns focus to content & collapses rail.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.runAsync(() => db.close());
  });

  testWidgets('Free Cinema rail item appears in Xtream mode and hides IPTV Library tab', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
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
      createdAt: DateTime(2026, 12, 17),
    );
    final authCubit = AuthCubit(repository: _FakeAuthRepo(xtreamSession))
      ..emit(AuthSuccess(xtreamSession));

    late AppDatabase db;
    await tester.runAsync(() async {
      db = AppDatabase(NativeDatabase.memory());
    });

    final router = buildTestRouter(db);
    await tester.pumpWidget(
      BlocProvider<AuthCubit>.value(
        value: authCubit,
        child: MaterialApp.router(
          theme: AppTheme.darkTheme,
          routerConfig: router,
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.local_movies_rounded), findsOneWidget);
    await tester.tap(find.byIcon(Icons.local_movies_rounded));
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();

    expect(find.text('🔥 Movies'), findsOneWidget);
    expect(find.text('📺 TV Series'), findsOneWidget);
    expect(find.text('📂 IPTV Library'), findsNothing);
    expect(find.text('Inception'), findsOneWidget);

    // Switch to IPTV Movies TV view (no top tabs to the left of Search), then press Left from search TvTextField -> opens rail.
    await tester.tap(find.byIcon(Icons.movie_rounded));
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);

    expect(tester.takeException(), isNull);

    await tester.runAsync(() async {
      await authCubit.close();
      await db.close();
    });
  });

  testWidgets('Free Cinema rail item reacts to AuthCubit playlist switches and Back collapses open rail on Home', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final demoSession = PlaylistSource(
      id: 'free_demo',
      name: 'Free International Feeds',
      type: PlaylistType.freeDemo,
      createdAt: DateTime(2026, 12, 17),
    );
    final xtreamSession = PlaylistSource(
      id: 'xt_1',
      name: 'alice',
      type: PlaylistType.xtream,
      serverUrl: 'http://panel.test:8080',
      username: 'alice',
      password: 'secret',
      createdAt: DateTime(2026, 12, 17),
    );
    final authCubit = AuthCubit(repository: _FakeAuthRepo(demoSession))
      ..emit(AuthSuccess(demoSession));

    late AppDatabase db;
    await tester.runAsync(() async {
      db = AppDatabase(NativeDatabase.memory());
    });

    final router = GoRouter(
      initialLocation: '/dashboard',
      routes: [
        ShellRoute(
          builder: (context, state, child) => TvNavigationShell(
            location: state.uri.toString(),
            child: child,
          ),
          routes: [
            GoRoute(
              path: '/dashboard',
              builder: (context, state) => Scaffold(
                body: Center(
                  child: TvFocusable(
                    autofocus: true,
                    onPressed: () {},
                    child: const Text('Home Focus Target'),
                  ),
                ),
              ),
            ),
            GoRoute(
              path: '/live',
              builder: (context, state) => LiveTvScreen(cubit: LiveTvCubit(database: db)),
            ),
            GoRoute(
              path: '/movies',
              builder: (context, state) => const Scaffold(body: Text('Movies Stub')),
            ),
          ],
        ),
      ],
    );

    await tester.pumpWidget(
      BlocProvider<AuthCubit>.value(
        value: authCubit,
        child: MaterialApp.router(
          theme: AppTheme.darkTheme,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.local_movies_rounded), findsNothing);

    authCubit.emit(AuthSuccess(xtreamSession));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.local_movies_rounded), findsOneWidget);

    // Expand rail from Home, then press Back -> collapses rail instead of popping route.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('Free Cinema'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Free Cinema'), findsNothing);
    expect(find.text('Home Focus Target'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.runAsync(() async {
      await authCubit.close();
      await db.close();
    });
  });
}
