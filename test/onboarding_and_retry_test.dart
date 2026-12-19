import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/core/constants/free_legal_channels.dart';
import 'package:nova_iptv/core/database/app_database.dart';
import 'package:nova_iptv/core/models/parsed_stream_item.dart';
import 'package:nova_iptv/core/network/api_client.dart';
import 'package:nova_iptv/core/network/retry_interceptor.dart';
import 'package:nova_iptv/core/security/session_vault.dart';
import 'package:nova_iptv/features/onboarding/data/repositories/playlist_repository.dart';
import 'package:nova_iptv/features/onboarding/data/sources/xtream_service.dart';
import 'package:nova_iptv/features/onboarding/domain/models/playlist_source.dart';
import 'package:nova_iptv/features/onboarding/domain/repositories/i_playlist_repository.dart';
import 'package:nova_iptv/features/onboarding/logic/auth_cubit.dart';
import 'package:nova_iptv/features/onboarding/logic/auth_state.dart';

class _StubRepo implements IPlaylistRepository {
  PlaylistSource? savedSession;
  @override
  PlaylistSource? get activeSession => savedSession;
  bool throwOnSaved = false;
  int demoCalls = 0;
  Completer<PlaylistSource>? pendingDemo;
  Object? demoError;

  @override
  Future<void> clearSession() async {
    savedSession = null;
  }

  @override
  Future<PlaylistSource?> getSavedSession() async {
    if (throwOnSaved) throw Exception('vault read failed');
    return savedSession;
  }

  @override
  Future<PlaylistSource> loadFreeLegalDemo({
    void Function(String message)? onProgress,
  }) async {
    demoCalls++;
    if (demoError != null) throw demoError!;
    if (pendingDemo != null) return pendingDemo!.future;
    return PlaylistSource(
      id: 'free_demo',
      name: 'Free International Feeds',
      type: PlaylistType.freeDemo,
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

  @override
  Future<PlaylistSource> loginXtream({
    required String serverUrl,
    required String username,
    required String password,
    void Function(String message)? onProgress,
  }) =>
      throw UnimplementedError();
}

class _FakeHttpAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options, int attempt) handler;
  int attempts = 0;

  _FakeHttpAdapter(this.handler);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    attempts++;
    return handler(options, attempts);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('PlaylistRepository Free Demo', () {
    late Directory tempDir;
    late AppDatabase db;
    late PlaylistRepository repository;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('novastream_demo_test_');
      db = AppDatabase(NativeDatabase.memory());
      final apiClient = ApiClient(customDio: Dio());
      repository = PlaylistRepository(
        xtreamService: XtreamService(apiClient: apiClient),
        apiClient: apiClient,
        database: db,
        customSessionVault: SessionVault(customDirectory: tempDir),
      );
    });

    tearDown(() async {
      await db.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('loadFreeLegalDemo seeds all free channels into SQLite and saves free_demo session', () async {
      final source = await repository.loadFreeLegalDemo();
      expect(source.id, 'free_demo');
      expect(source.type, PlaylistType.freeDemo);

      final live = await db.searchStreams('', type: StreamType.live);
      final movies = await db.searchStreams('', type: StreamType.movie);
      expect(movies, isEmpty);
      expect(live.length + movies.length, FreeLegalChannels.channels.length);

      final restored = await repository.getSavedSession();
      expect(restored?.id, 'free_demo');
      expect(restored?.type, PlaylistType.freeDemo);
    });
  });

  group('AuthCubit', () {
    test('checkSavedSession emits AuthLoading then AuthInitial when empty, and AuthSuccess when saved', () async {
      final repo = _StubRepo();
      final cubit = AuthCubit(repository: repo);
      final states = <AuthState>[];
      final sub = cubit.stream.listen(states.add);

      expect(await cubit.checkSavedSession(), isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(states.map((s) => s.runtimeType).toList(), [AuthLoading, AuthInitial]);

      states.clear();
      repo.savedSession = PlaylistSource(
        id: 'free_demo',
        name: 'Free International Feeds',
        type: PlaylistType.freeDemo,
        createdAt: DateTime(2026, 12, 16),
      );
      expect(await cubit.checkSavedSession(), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(states.map((s) => s.runtimeType).toList(), [AuthLoading, AuthSuccess]);

      await sub.cancel();
      await cubit.close();
    });

    test('loadFreeDemo guards against concurrent calls while loading and emits AuthFailure on error', () async {
      final repo = _StubRepo()..pendingDemo = Completer<PlaylistSource>();
      final cubit = AuthCubit(repository: repo);

      final first = cubit.loadFreeDemo();
      final second = cubit.loadFreeDemo();
      expect(repo.demoCalls, 1);

      repo.pendingDemo!.complete(
        PlaylistSource(
          id: 'free_demo',
          name: 'Free International Feeds',
          type: PlaylistType.freeDemo,
          createdAt: DateTime(2026, 12, 16),
        ),
      );
      await Future.wait([first, second]);
      expect(cubit.state, isA<AuthSuccess>());

      repo.pendingDemo = null;
      repo.demoError = Exception('disk full');
      await cubit.loadFreeDemo();
      expect(cubit.state, isA<AuthFailure>());

      await cubit.close();
    });
  });

  group('RetryInterceptor', () {
    test('retries transient 503 up to maxRetries and resolves when next attempt succeeds', () async {
      final dio = Dio();
      final adapter = _FakeHttpAdapter((options, attempt) async {
        if (attempt <= 2) {
          return ResponseBody.fromString('unavailable', 503);
        }
        return ResponseBody.fromString(
          jsonEncode({'ok': true}),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
      dio.httpClientAdapter = adapter;
      dio.interceptors.add(RetryInterceptor(dio: dio, maxRetries: 2, initialDelay: Duration.zero));

      final res = await dio.get<Map<String, dynamic>>('https://example.test/ping');
      expect(res.data?['ok'], isTrue);
      expect(adapter.attempts, 3);
    });

    test('stops retrying when request exceeds maxRetries and aborts if cancelled during backoff', () async {
      final dio = Dio();
      final failAdapter = _FakeHttpAdapter((_, _) async => ResponseBody.fromString('err', 503));
      dio.httpClientAdapter = failAdapter;
      dio.interceptors.add(RetryInterceptor(dio: dio, maxRetries: 2, initialDelay: Duration.zero));

      await expectLater(dio.get('https://example.test/fail'), throwsA(isA<DioException>()));
      expect(failAdapter.attempts, 3); // 1 initial + 2 retries

      final cancelToken = CancelToken();
      final cancelDio = Dio();
      final cancelAdapter = _FakeHttpAdapter((_, _) async {
        Future.delayed(const Duration(milliseconds: 5), () => cancelToken.cancel('user_cancelled'));
        throw DioException(
          requestOptions: RequestOptions(path: 'https://example.test/cancel', cancelToken: cancelToken),
          type: DioExceptionType.connectionTimeout,
        );
      });
      cancelDio.httpClientAdapter = cancelAdapter;
      cancelDio.interceptors.add(
        RetryInterceptor(
          dio: cancelDio,
          maxRetries: 2,
          initialDelay: const Duration(milliseconds: 30),
        ),
      );

      await expectLater(
        cancelDio.get('https://example.test/cancel', cancelToken: cancelToken),
        throwsA(isA<DioException>()),
      );
      expect(cancelAdapter.attempts, 1);
    });
  });
}
