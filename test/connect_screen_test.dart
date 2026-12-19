import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/core/theme/app_theme.dart';
import 'package:nova_iptv/core/widgets/tv_focusable.dart';
import 'package:nova_iptv/features/onboarding/domain/models/playlist_source.dart';
import 'package:nova_iptv/features/onboarding/domain/repositories/i_playlist_repository.dart';
import 'package:nova_iptv/features/onboarding/logic/auth_cubit.dart';
import 'package:nova_iptv/features/onboarding/logic/auth_state.dart';
import 'package:nova_iptv/features/onboarding/ui/connect_screen.dart';

class MockPlaylistRepository implements IPlaylistRepository {
  @override
  PlaylistSource? get activeSession => null;

  @override
  Future<void> clearSession() async {}

  @override
  Future<PlaylistSource> loginXtream({
    required String serverUrl,
    required String username,
    required String password,
    void Function(String message)? onProgress,
  }) async {
    return PlaylistSource(
      id: 'mock_1',
      name: username,
      type: PlaylistType.xtream,
      createdAt: DateTime.now(),
    );
  }

  @override
  Future<PlaylistSource> ingestM3u({
    required String name,
    required String contentOrUrl,
    bool isUrl = true,
    void Function(String message)? onProgress,
  }) async {
    return PlaylistSource(
      id: 'mock_2',
      name: name,
      type: PlaylistType.m3u,
      createdAt: DateTime.now(),
    );
  }

  @override
  Future<PlaylistSource> loadFreeLegalDemo({
    void Function(String message)? onProgress,
  }) async {
    return PlaylistSource(
      id: 'free_demo',
      name: 'Free Demo',
      type: PlaylistType.freeDemo,
      createdAt: DateTime.now(),
    );
  }

  @override
  Future<PlaylistSource?> getSavedSession() async {
    return null;
  }
}

void main() {
  testWidgets('ConnectScreen renders tab options and switching works', (WidgetTester tester) async {
    final mockRepo = MockPlaylistRepository();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: BlocProvider<AuthCubit>(
          create: (_) => AuthCubit(repository: mockRepo),
          child: const ConnectScreen(),
        ),
      ),
    );

    // Verify initial Xtream tab is rendered
    expect(find.text('Xtream Codes'), findsOneWidget);
    expect(find.text('M3U URL'), findsOneWidget);
    expect(find.text('Free Demo'), findsOneWidget);
    expect(find.text('Connect to Server'), findsOneWidget);

    // Password field starts obscured and toggles visibility when tapping the eye button.
    expect(tester.widget<TextField>(find.byType(TextField).at(2)).obscureText, isTrue);
    await tester.tap(find.byIcon(Icons.visibility_off));
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField).at(2)).obscureText, isFalse);
    expect(find.byIcon(Icons.visibility), findsOneWidget);

    // Tap M3U tab
    await tester.ensureVisible(find.text('M3U URL'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('M3U URL'));
    await tester.pumpAndSettle();

    expect(find.text('Ingest Playlist'), findsOneWidget);

    // Tap Free Demo tab
    await tester.tap(find.text('Free Demo'));
    await tester.pumpAndSettle();

    expect(find.text('Launch Free Demo Mode'), findsOneWidget);
  });

  testWidgets('ConnectScreen does not overflow on narrow constrained screens (e.g. 296px width)',
      (WidgetTester tester) async {
    final mockRepo = MockPlaylistRepository();

    tester.view.physicalSize = const Size(296, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    FlutterErrorDetails? caughtDetails;
    final originalOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      caughtDetails = details;
    };

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: BlocProvider<AuthCubit>(
          create: (_) => AuthCubit(repository: mockRepo),
          child: const ConnectScreen(),
        ),
      ),
    );

    FlutterError.onError = originalOnError;
    expect(caughtDetails, isNull);
  });

  testWidgets('ConnectScreen shows TvBackButton when pushed and disables tabs while loading',
      (WidgetTester tester) async {
    final mockRepo = MockPlaylistRepository();
    final authCubit = AuthCubit(repository: mockRepo);

    await tester.pumpWidget(
      BlocProvider<AuthCubit>.value(
        value: authCubit,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const ConnectScreen()),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(TvBackButton), findsOneWidget);
    expect(tester.getSize(find.byType(TvBackButton)).width, lessThanOrEqualTo(56));

    authCubit.emit(const AuthLoading(statusMessage: 'Connecting...'));
    await tester.pump();

    // Tapping M3U URL while loading must not switch tabs or crash.
    await tester.tap(find.text('M3U URL'), warnIfMissed: false);
    await tester.pump();
    expect(find.text('Connecting...'), findsOneWidget);

    await authCubit.close();
  });
}
