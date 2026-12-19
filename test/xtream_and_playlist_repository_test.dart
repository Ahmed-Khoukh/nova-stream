import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/core/database/app_database.dart';
import 'package:nova_iptv/core/models/parsed_stream_item.dart';
import 'package:nova_iptv/core/network/api_client.dart';
import 'package:nova_iptv/core/network/network_exceptions.dart';
import 'package:nova_iptv/core/security/session_vault.dart';
import 'package:nova_iptv/features/onboarding/data/repositories/playlist_repository.dart';
import 'package:nova_iptv/features/onboarding/data/sources/xtream_service.dart';
import 'package:nova_iptv/features/onboarding/domain/models/playlist_source.dart';

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late Dio mockDio;
  late PlaylistRepository repository;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('novastream_repo_test_');
    db = AppDatabase(NativeDatabase.memory());
    mockDio = Dio();

    mockDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final action = options.queryParameters['action'];
          if (action == null) {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'user_info': {
                    'auth': 1,
                    'status': 'Active',
                    'exp_date': '1893456000',
                    'max_connections': '2',
                  },
                },
              ),
            );
          }
          if (action == 'get_live_categories') {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: [
                  {'category_id': '1', 'category_name': 'Sports'},
                ],
              ),
            );
          }
          if (action == 'get_vod_categories') {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: [
                  {'category_id': '1', 'category_name': 'Cinema'},
                ],
              ),
            );
          }
          if (action == 'get_live_streams') {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: [
                  {'stream_id': 105, 'name': 'beIN Sports 1', 'category_id': '1'},
                ],
              ),
            );
          }
          if (action == 'get_vod_streams') {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: [
                  {'stream_id': 105, 'name': 'Inception', 'category_id': '1', 'container_extension': 'mp4'},
                ],
              ),
            );
          }
          return handler.resolve(Response(requestOptions: options, statusCode: 404));
        },
      ),
    );

    final apiClient = ApiClient(customDio: mockDio);
    final xtreamService = XtreamService(apiClient: apiClient);
    repository = PlaylistRepository(
      xtreamService: xtreamService,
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

  test('Xtream login scopes IDs per server, keeps credentials out of SQLite, and preserves favorites/continue watching on re-sync', () async {
    final session = await repository.loginXtream(
      serverUrl: 'http://iptv.example.com:8080/player_api.php',
      username: 'alice',
      password: 'secret',
    );

    final prefix = XtreamService.accountPrefix('http://iptv.example.com:8080', 'alice');
    final liveId = 'xt_${prefix}_live_105';
    final vodId = 'xt_${prefix}_vod_105';

    final liveChannels = await db.getStreamsByCategory('Sports', StreamType.live);
    final vodMovies = await db.getStreamsByCategory('Cinema', StreamType.movie);
    expect(liveChannels.length, 1);
    expect(vodMovies.length, 1);
    expect(liveChannels.first.id, liveId);
    expect(vodMovies.first.id, vodId);
    expect(liveChannels.first.streamUrl, 'xtream://live/105.ts');
    expect(vodMovies.first.streamUrl, 'xtream://movie/105.mp4');
    expect(liveChannels.first.streamUrl, isNot(contains('secret')));
    expect(
      XtreamService.resolveStreamUrl(vodMovies.first.streamUrl, session),
      'http://iptv.example.com:8080/movie/alice/secret/105.mp4',
    );

    // User favorites live channel, starts watching VOD movie, and watches a dynamic TMDB movie
    await db.setFavorite(liveId, true);
    await db.upsertPlaybackPosition(
      id: vodId,
      title: 'Inception',
      streamUrl: vodMovies.first.streamUrl,
      positionSeconds: 600,
      durationSeconds: 7200,
    );
    await db.upsertPlaybackPosition(
      id: 'tmdb_550',
      title: 'Fight Club',
      streamUrl: 'https://cdn.example.com/fightclub.mp4',
      positionSeconds: 900,
      durationSeconds: 8300,
    );

    // Ensure non-TMDB IDs starting with "tmdb" (e.g. "tmdb123") are NOT spared by LIKE '_' wildcard
    await db.upsertPlaybackPosition(
      id: 'tmdb123',
      title: 'Non TMDB Collision',
      streamUrl: 'xtream://movie/tmdb123.mp4',
      positionSeconds: 400,
      durationSeconds: 5000,
    );

    // Preserve same-account episode progress across refresh; drop it when switching servers
    final seriesEpId = 'xt_${prefix}_series_501_ep_8800';
    await db.upsertPlaybackPosition(
      id: seriesEpId,
      title: 'Chernobyl',
      streamUrl: 'xtream://series/8800.mp4',
      positionSeconds: 700,
      durationSeconds: 3600,
    );

    // Re-sync same server preserves live fav, vod resume, series episode resume, and tmdb_*
    await repository.loginXtream(
      serverUrl: 'http://iptv.example.com:8080',
      username: 'alice',
      password: 'secret',
    );

    final favsAfter = await db.getFavorites();
    final cwAfter = await db.getContinueWatching();
    expect(favsAfter.map((e) => e.id), contains(liveId));
    expect(cwAfter.map((e) => e.id), containsAll([vodId, seriesEpId, 'tmdb_550']));
    expect(cwAfter.map((e) => e.id), isNot(contains('tmdb123')));

    // Switching to another Xtream server does NOT inherit Server A's favorites/resume positions
    await repository.loginXtream(
      serverUrl: 'http://other.example.com:8080',
      username: 'alice',
      password: 'secret',
    );
    final favsOtherServer = await db.getFavorites();
    final cwOtherServer = await db.getContinueWatching();
    expect(favsOtherServer.map((e) => e.id), isNot(contains(liveId)));
    expect(cwOtherServer.map((e) => e.id), isNot(contains(vodId)));
    expect(cwOtherServer.map((e) => e.id), isNot(contains(seriesEpId)));
  });

  test('XtreamService handles auth errors, URL cleanup, special chars, series, and fallback extensions', () async {
    expect(
      XtreamService.normalizeUrl(' http://panel.test:8080/player_api.php/// '),
      'http://panel.test:8080',
    );

    final specialSession = PlaylistSource(
      id: 'xt_special',
      name: 'user#1',
      type: PlaylistType.xtream,
      serverUrl: 'http://panel.test:8080/',
      username: 'a/b?c',
      password: 'p#s%w',
      createdAt: DateTime(2026, 12, 16),
    );
    final encodedLive = XtreamService.resolveStreamUrl('xtream://live/99.ts', specialSession);
    expect(encodedLive, 'http://panel.test:8080/live/a%2Fb%3Fc/p%23s%25w/99.ts');
    expect(XtreamService.toStoredStreamUrl(encodedLive, specialSession), 'xtream://live/99.ts');
    expect(
      XtreamService.hlsBackupForLiveUrl(encodedLive),
      'http://panel.test:8080/live/a%2Fb%3Fc/p%23s%25w/99.m3u8',
    );

    final subpathSession = PlaylistSource(
      id: 'xt_sub',
      name: 'sub',
      type: PlaylistType.xtream,
      serverUrl: 'http://panel.test:8080/iptv',
      username: 'u1',
      password: 'p1',
      createdAt: DateTime(2026, 12, 16),
    );
    final subpathUrl = XtreamService.resolveStreamUrl('xtream://movie/42.mkv', subpathSession);
    expect(subpathUrl, 'http://panel.test:8080/iptv/movie/u1/p1/42.mkv');
    expect(XtreamService.toStoredStreamUrl(subpathUrl, subpathSession), 'xtream://movie/42.mkv');

    final edgeDio = Dio();
    Object? nextAuthUserInfo = {'auth': '0', 'status': 'Active'};
    edgeDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final action = options.queryParameters['action'];
          if (action == null) {
            return handler.resolve(
              Response(requestOptions: options, statusCode: 200, data: {'user_info': nextAuthUserInfo}),
            );
          }
          if (action == 'get_vod_streams') {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: json.encode([
                  'bad_row',
                  {'stream_id': 77, 'name': 'Short Clip', 'category_id': '1', 'container_extension': ''},
                ]),
              ),
            );
          }
          if (action == 'get_series') {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: json.encode([
                  {'series_id': 501, 'name': 'Chernobyl', 'category_id': '2'},
                ]),
              ),
            );
          }
          if (action == 'get_series_info') {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'episodes': {
                    '1': [
                      {'id': '8801', 'episode_num': 2, 'title': 'Please Remain Calm', 'container_extension': 'mkv'},
                      {'id': '8800', 'episode_num': 1, 'title': '1:23:45', 'container_extension': ''},
                    ],
                  },
                },
              ),
            );
          }
          return handler.resolve(Response(requestOptions: options, statusCode: 200, data: []));
        },
      ),
    );

    final service = XtreamService(apiClient: ApiClient(customDio: edgeDio));

    // "auth": "0" string
    await expectLater(
      service.authenticate(serverUrl: 'http://panel.test', username: 'u', password: 'p'),
      throwsA(isA<UnauthorizedNetworkException>()),
    );

    // PHP empty array [] for user_info
    nextAuthUserInfo = <dynamic>[];
    await expectLater(
      service.authenticate(serverUrl: 'http://panel.test', username: 'u', password: 'p'),
      throwsA(isA<UnauthorizedNetworkException>()),
    );

    // Expired status even with auth: 1
    nextAuthUserInfo = {'auth': 1, 'status': 'Expired'};
    await expectLater(
      service.authenticate(serverUrl: 'http://panel.test', username: 'u', password: 'p'),
      throwsA(isA<UnauthorizedNetworkException>()),
    );

    // Plain JSON string isolate parsing, bad row skipped, empty ext -> mp4
    final vod = await service.getVodStreams(serverUrl: 'http://panel.test', username: 'u', password: 'p');
    expect(vod.length, 1);
    expect(vod.first.streamUrl, 'xtream://movie/77.mp4');

    // Series list + getSeriesInfo sorted seasons/episodes + empty ext -> mp4
    final series = await service.getSeries(serverUrl: 'http://panel.test', username: 'u', password: 'p');
    expect(series.length, 1);
    expect(series.first.type, StreamType.series);
    expect(series.first.streamUrl, 'xtream://series_info/501');

    final seasons = await service.getSeriesInfo(
      serverUrl: 'http://panel.test',
      username: 'u',
      password: 'p',
      seriesId: '501',
    );
    expect(seasons.keys.toList(), [1]);
    expect(seasons[1]!.map((e) => e.episodeNum).toList(), [1, 2]);
    expect(seasons[1]!.first.streamUrl, 'xtream://series/8800.mp4');
    expect(seasons[1]!.last.streamUrl, 'xtream://series/8801.mkv');
  });

  test('XtreamService decodes string JSON replies (text/html panels) and loginXtream rethrows stream errors when catalog is empty', () async {
    final textHtmlDio = Dio();
    bool failAllStreams = false;
    textHtmlDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final action = options.queryParameters['action'];
          if (action == null) {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: json.encode({
                  'user_info': {'auth': 1, 'status': 'Active'},
                }),
              ),
            );
          }
          if (action == 'get_live_categories') {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: json.encode([
                  {'category_id': '1', 'category_name': 'News'},
                ]),
              ),
            );
          }
          if (action == 'get_series_info') {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: json.encode({
                  'episodes': {
                    '1': [
                      {'id': '700', 'episode_num': 1, 'title': 'Pilot', 'container_extension': 'mp4'},
                    ],
                  },
                }),
              ),
            );
          }
          if (failAllStreams && (action == 'get_live_streams' || action == 'get_vod_streams' || action == 'get_series')) {
            return handler.reject(
              DioException(requestOptions: options, type: DioExceptionType.receiveTimeout),
            );
          }
          return handler.resolve(Response(requestOptions: options, statusCode: 200, data: '[]'));
        },
      ),
    );

    final textClient = ApiClient(customDio: textHtmlDio);
    final textService = XtreamService(apiClient: textClient);
    final textRepo = PlaylistRepository(
      xtreamService: textService,
      apiClient: textClient,
      database: db,
      customSessionVault: SessionVault(customDirectory: tempDir),
    );

    final auth = await textService.authenticate(serverUrl: 'http://panel.test', username: 'u', password: 'p');
    expect(auth.status, 'Active');
    final cats = await textService.getLiveCategories(serverUrl: 'http://panel.test', username: 'u', password: 'p');
    expect(cats.single['category_name'], 'News');
    final info = await textService.getSeriesInfo(
      serverUrl: 'http://panel.test',
      username: 'u',
      password: 'p',
      seriesId: '1',
    );
    expect(info[1]!.single.title, 'Pilot');

    failAllStreams = true;
    await expectLater(
      textRepo.loginXtream(serverUrl: 'http://panel.test', username: 'u', password: 'p'),
      throwsA(isA<TimeoutNetworkException>()),
    );
  });

  test('clearSession purges Xtream catalog while preserving TMDB rows, and episode IDs stay isolated from series list', () async {
    await repository.loginXtream(
      serverUrl: 'http://iptv.example.com:8080',
      username: 'alice',
      password: 'secret',
    );
    final prefix = XtreamService.accountPrefix('http://iptv.example.com:8080', 'alice');
    final episodeId = 'xt_${prefix}_series_501_s1_e2_ep_8801';

    expect(XtreamService.extractSeriesId(entryId: 'xt_${prefix}_series_501'), '501');
    expect(XtreamService.extractSeriesId(entryId: episodeId), isNull);

    await db.upsertPlaybackPosition(
      id: episodeId,
      title: 'Chernobyl',
      streamUrl: 'xtream://series/8801.mkv',
      streamType: 'xtream_episode',
      positionSeconds: 300,
      durationSeconds: 3600,
    );
    await db.upsertPlaybackPosition(
      id: 'tmdb_550',
      title: 'Fight Club',
      streamUrl: 'https://cdn.example.com/fc.mp4',
      positionSeconds: 500,
      durationSeconds: 7200,
    );

    final episodeId2 = 'xt_${prefix}_series_501_s1_e3_ep_8802';
    await db.upsertPlaybackPosition(
      id: episodeId2,
      title: 'Chernobyl',
      streamUrl: 'xtream://series/8802.mkv',
      streamType: 'xtream_episode',
      positionSeconds: 450,
      durationSeconds: 3600,
      updatedAt: DateTime.now().add(const Duration(seconds: 5)),
    );

    final seriesRows = await db.getStreamsPage(type: StreamType.series);
    expect(seriesRows.map((e) => e.id), isNot(contains(episodeId)));
    final cwIds = (await db.getContinueWatching()).map((e) => e.id).toList();
    expect(cwIds, contains(episodeId2));
    expect(cwIds, isNot(contains(episodeId)));

    await db.clearPlaybackPosition(episodeId2);
    expect((await db.getContinueWatching()).map((e) => e.id), ['tmdb_550']);

    await repository.clearSession();
    expect(await db.getStreamsPage(type: StreamType.live), isEmpty);
    expect(await db.getStreamsPage(type: StreamType.movie), isEmpty);
    expect((await db.getContinueWatching()).map((e) => e.id), ['tmdb_550']);

    // Legacy TMDB series rows (streamType: 'series') never leak into IPTV Series catalog/search.
    await db.upsertPlaybackPosition(
      id: 'tmdb_219290_s1_e1',
      title: 'زهور الدم',
      streamUrl: 'https://cdn.example.com/ep1.m3u8',
      categoryName: 'Turkish Drama',
      streamType: 'series',
      positionSeconds: 200,
      durationSeconds: 2700,
    );
    expect(await db.getCategoryNames(StreamType.series), isEmpty);
    expect(await db.getStreamsPage(type: StreamType.series), isEmpty);
    expect(await db.searchStreams('زهور', type: StreamType.series), isEmpty);
    expect((await db.getContinueWatching()).map((e) => e.id), contains('tmdb_219290_s1_e1'));
  });

  test('Unmapped numeric/empty Xtream category IDs map to Uncategorized', () async {
    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final action = options.queryParameters['action'];
          if (action == null) {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'user_info': {'auth': 1, 'status': 'Active'},
                },
              ),
            );
          }
          if (action == 'get_live_streams') {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: [
                  {'stream_id': 1, 'name': 'Ch 0', 'category_id': '0'},
                  {'stream_id': 2, 'name': 'Ch Empty', 'category_id': ''},
                  {'stream_id': 3, 'name': 'Ch Unmapped', 'category_id': '999'},
                  {'stream_id': 4, 'name': 'Ch Named', 'category_id': '5'},
                ],
              ),
            );
          }
          if (action == 'get_live_categories') {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: [
                  {'category_id': '5', 'category_name': 'Sports'},
                ],
              ),
            );
          }
          return handler.resolve(Response(requestOptions: options, statusCode: 200, data: []));
        },
      ),
    );

    final testApiClient = ApiClient(customDio: dio);
    final repo = PlaylistRepository(
      xtreamService: XtreamService(apiClient: testApiClient),
      apiClient: testApiClient,
      database: db,
      customSessionVault: SessionVault(customDirectory: tempDir),
    );

    await repo.loginXtream(
      serverUrl: 'http://iptv.example.com:8080',
      username: 'alice',
      password: 'secret',
    );

    final rows = await db.getStreamsPage(type: StreamType.live);
    final byTitle = {for (final r in rows) r.title: r.categoryName};
    expect(byTitle['Ch 0'], 'Uncategorized');
    expect(byTitle['Ch Empty'], 'Uncategorized');
    expect(byTitle['Ch Unmapped'], 'Uncategorized');
    expect(byTitle['Ch Named'], 'Sports');
  });

  test('loginXtream fetches bulk catalogs sequentially and retries failed series once', () async {
    var inFlightBulk = 0;
    var maxConcurrentBulk = 0;
    var seriesAttempts = 0;
    final bulkOrder = <String>[];

    final dio = Dio(
      BaseOptions(
        validateStatus: (status) => status != null && status >= 200 && status < 400,
      ),
    );
    dio.httpClientAdapter = _CallbackAdapter((options, _, _) async {
      final action = options.queryParameters['action'];
      if (action == null) {
        return ResponseBody.fromString(
          jsonEncode({
            'user_info': {'auth': 1, 'status': 'Active'},
          }),
          200,
          headers: {Headers.contentTypeHeader: ['application/json']},
        );
      }
      if (action == 'get_live_streams' || action == 'get_vod_streams' || action == 'get_series') {
        inFlightBulk++;
        if (inFlightBulk > maxConcurrentBulk) maxConcurrentBulk = inFlightBulk;
        bulkOrder.add(action);
        await Future<void>.delayed(const Duration(milliseconds: 15));
        inFlightBulk--;

        if (action == 'get_live_streams') {
          return ResponseBody.fromString(
            jsonEncode([
              {'stream_id': 1, 'name': 'Live 1', 'category_id': '1'},
            ]),
            200,
          );
        }
        if (action == 'get_vod_streams') {
          return ResponseBody.fromString(
            jsonEncode([
              {'stream_id': 2, 'name': 'Vod 1', 'category_id': '2'},
            ]),
            200,
          );
        }
        seriesAttempts++;
        if (seriesAttempts == 1) {
          return ResponseBody.fromString('Rate limited', 429);
        }
        return ResponseBody.fromString(
          jsonEncode([
            {'series_id': 30, 'name': 'Recovered Series', 'category_id': '3'},
          ]),
          200,
        );
      }
      return ResponseBody.fromString('[]', 200);
    });

    final testApiClient = ApiClient(customDio: dio);
    final repo = PlaylistRepository(
      xtreamService: XtreamService(apiClient: testApiClient),
      apiClient: testApiClient,
      database: db,
      customSessionVault: SessionVault(customDirectory: tempDir),
    );

    await repo.loginXtream(
      serverUrl: 'http://iptv.example.com:8080',
      username: 'alice',
      password: 'secret',
    );

    expect(maxConcurrentBulk, 1);
    expect(bulkOrder, ['get_live_streams', 'get_vod_streams', 'get_series', 'get_series']);
    final seriesRows = await db.getStreamsPage(type: StreamType.series);
    expect(seriesRows.map((e) => e.title).toList(), ['Recovered Series']);
  });
}

class _CallbackAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) _onFetch;

  _CallbackAdapter(this._onFetch);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      _onFetch(options, requestStream, cancelFuture);

  @override
  void close({bool force = false}) {}
}
