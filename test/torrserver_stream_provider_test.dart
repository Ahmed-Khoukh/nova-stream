import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/features/vod/data/sources/tmdb_service.dart';
import 'package:nova_iptv/features/vod/data/sources/torrserver_stream_provider.dart';
import 'package:nova_iptv/features/vod/domain/models/stream_source.dart';

void main() {
  group('TorrServerStreamProvider', () {
    test('returns null immediately when TorrServer /echo is unreachable', () async {
      int trackerCalls = 0;
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              if (options.uri.path.endsWith('/echo')) {
                return handler.reject(DioException(requestOptions: options, type: DioExceptionType.connectionError));
              }
              trackerCalls++;
              return handler.reject(DioException(requestOptions: options));
            },
          ),
        );

      final provider = TorrServerStreamProvider(customDio: dio);
      final res = await provider.resolve(
        tmdbId: 27205,
        title: 'Inception',
        isTv: false,
        year: 2010,
      );

      expect(res, isNull);
      expect(trackerCalls, 0);
    });

    test('resolves best-seeded 1080p movie from apibay and picks largest video file from TorrServer', () async {
      Map<String, dynamic>? addedPayload;
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              final url = options.uri.toString();
              if (url.contains('api.themoviedb.org')) {
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {'imdb_id': 'tt1375666'},
                ));
              }
              if (url.contains('/echo')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: 'MatriX.135'));
              }
              if (url.contains('apibay.org')) {
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: [
                    {
                      'id': '1',
                      'name': 'Inception.2010.CAM.x264',
                      'info_hash': '1111111111111111111111111111111111111111',
                      'seeders': '999',
                      'size': '1200000000',
                      'imdb': 'tt1375666',
                    },
                    {
                      'id': '2',
                      'name': 'Inception (2010) 1080p BrRip x264 - 1.85GB - YIFY',
                      'info_hash': '224BF45881252643DFC2E71ABC7B2660A21C68C4',
                      'seeders': '885',
                      'size': '1991613584',
                      'imdb': 'tt1375666',
                    },
                    {
                      'id': '3',
                      'name': 'Inception 2010 BluRay 2160p AV1',
                      'info_hash': '2849211F150E966EF7924F43AEC22727A644E10D',
                      'seeders': '335',
                      'size': '9563173563',
                      'imdb': 'tt1375666',
                    },
                  ],
                ));
              }
              if (url.endsWith('/torrents')) {
                addedPayload = options.data as Map<String, dynamic>?;
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'hash': '224bf45881252643dfc2e71abc7b2660a21c68c4',
                    'file_stats': [
                      {'id': 1, 'path': 'Inception/sample.mp4', 'length': 50000000},
                      {'id': 2, 'path': 'Inception/Inception.2010.1080p.mp4', 'length': 1991613584},
                      {'id': 3, 'path': 'Inception/README.txt', 'length': 200},
                    ],
                  },
                ));
              }
              if (options.uri.path.endsWith('/stream')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: ''));
              }
              return handler.reject(DioException(requestOptions: options));
            },
          ),
        );

      final provider = TorrServerStreamProvider(
        customDio: dio,
        customTmdbService: TmdbService(dio: dio),
        metadataPollDelay: Duration.zero,
      );
      final res = await provider.resolve(
        tmdbId: 27205,
        title: 'Inception',
        isTv: false,
        year: 2010,
        originalLanguage: 'en',
      );

      expect(res, isNotNull);
      expect(res!.url, 'http://127.0.0.1:8090/stream?link=224bf45881252643dfc2e71abc7b2660a21c68c4&index=2&play');
      expect(res.audioType, StreamAudioType.original);
      expect(res.quality, '1080p');
      expect(addedPayload?['link'], startsWith('magnet:?xt=urn:btih:224BF45881252643DFC2E71ABC7B2660A21C68C4'));
    });

    test('resolves exact S01E04 episode from eztvx.to and registers with TorrServer', () async {
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              final url = options.uri.toString();
              if (url.contains('api.themoviedb.org')) {
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {'imdb_id': 'tt0903747'},
                ));
              }
              if (url.contains('/echo')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: 'MatriX.135'));
              }
              if (url.contains('eztvx.to')) {
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'torrents': [
                      {
                        'hash': 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
                        'title': 'Breaking Bad S01E03 720p',
                        'season': '1',
                        'episode': '3',
                        'seeds': 500,
                        'size_bytes': '800000000',
                      },
                      {
                        'hash': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
                        'title': 'Breaking Bad S01E04 1080p x264',
                        'season': '1',
                        'episode': '4',
                        'seeds': 240,
                        'size_bytes': '1500000000',
                        'magnet_url': 'magnet:?xt=urn:btih:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb&dn=BB',
                      },
                    ],
                  },
                ));
              }
              if (url.contains('apibay.org')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: []));
              }
              if (url.endsWith('/torrents')) {
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {'hash': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'},
                ));
              }
              if (options.uri.path.endsWith('/stream')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: ''));
              }
              return handler.reject(DioException(requestOptions: options));
            },
          ),
        );

      final provider = TorrServerStreamProvider(
        customDio: dio,
        customTmdbService: TmdbService(dio: dio),
        metadataPollDelay: Duration.zero,
      );
      final res = await provider.resolve(
        tmdbId: 1396,
        title: 'Breaking Bad',
        isTv: true,
        season: 1,
        episode: 4,
      );

      expect(res, isNotNull);
      expect(res!.url, 'http://127.0.0.1:8090/stream?link=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb&index=1&play');
      expect(res.serverName, contains('240 seeds'));
    });

    test('polls action=get for missing file_stats and preloads largest mkv index', () async {
      Uri? preloadUri;
      int getCalls = 0;

      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              final url = options.uri.toString();
              if (url.contains('api.themoviedb.org')) {
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {'imdb_id': 'tt1375666'},
                ));
              }
              if (url.contains('/echo')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: 'MatriX.135'));
              }
              if (url.contains('apibay.org')) {
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: [
                    {
                      'id': '1',
                      'name': 'Inception (2010) 1080p WEB-DL',
                      'info_hash': 'cccccccccccccccccccccccccccccccccccccccc',
                      'seeders': '500',
                      'size': '2000000000',
                      'imdb': 'tt1375666',
                    },
                  ],
                ));
              }
              if (url.endsWith('/torrents')) {
                final data = options.data as Map<String, dynamic>?;
                if (data?['action'] == 'add') {
                  return handler.resolve(Response(
                    requestOptions: options,
                    statusCode: 200,
                    data: {'hash': 'cccccccccccccccccccccccccccccccccccccccc'},
                  ));
                }
                if (data?['action'] == 'get') {
                  getCalls++;
                  return handler.resolve(Response(
                    requestOptions: options,
                    statusCode: 200,
                    data: {
                      'hash': 'cccccccccccccccccccccccccccccccccccccccc',
                      'file_stats': [
                        {'id': 1, 'path': 'Inception/Featurette.mkv', 'length': 100000000},
                        {'id': 2, 'path': 'Inception/Inception.2010.1080p.mkv', 'length': 2000000000},
                      ],
                    },
                  ));
                }
              }
              if (options.uri.path.endsWith('/stream')) {
                if (options.uri.queryParameters.containsKey('stat')) {
                  return handler.resolve(Response(requestOptions: options, statusCode: 200, data: {}));
                }
                preloadUri = options.uri;
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: ''));
              }
              return handler.reject(DioException(requestOptions: options));
            },
          ),
        );

      final provider = TorrServerStreamProvider(
        customDio: dio,
        customTmdbService: TmdbService(dio: dio),
        metadataPollDelay: Duration.zero,
      );
      final res = await provider.resolve(
        tmdbId: 27205,
        title: 'Inception',
        isTv: false,
        year: 2010,
      );

      expect(getCalls, 1);
      expect(preloadUri, isNotNull);
      expect(preloadUri!.queryParameters.containsKey('preload'), isTrue);
      expect(preloadUri!.queryParameters['index'], '2');
      expect(res, isNotNull);
      expect(res!.url, 'http://127.0.0.1:8090/stream?link=cccccccccccccccccccccccccccccccccccccccc&index=2&play');
    });

    test('fetches file_stats from GET /stream?stat when action=add omits them (multi-file YTS)', () async {
      Uri? preloadUri;
      int getCalls = 0;

      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              final url = options.uri.toString();
              if (url.contains('api.themoviedb.org')) {
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {'imdb_id': 'tt9999999'},
                ));
              }
              if (url.contains('/echo')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: 'MatriX.152'));
              }
              if (url.contains('apibay.org')) {
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: [
                    {
                      'id': '85012063',
                      'name': 'The Odyssey (2026) [1080p] [BluRay] [5.1]',
                      'info_hash': '27dafe2828036f091d63293dce0db0bb148c5172',
                      'seeders': '6473',
                      'size': '3418723506',
                      'imdb': 'tt9999999',
                    },
                  ],
                ));
              }
              if (url.endsWith('/torrents')) {
                final data = options.data as Map<String, dynamic>?;
                if (data?['action'] == 'get') getCalls++;
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {'hash': '27dafe2828036f091d63293dce0db0bb148c5172'},
                ));
              }
              if (options.uri.path.endsWith('/stream')) {
                if (options.uri.queryParameters.containsKey('stat')) {
                  return handler.resolve(Response(
                    requestOptions: options,
                    statusCode: 200,
                    data: {
                      'hash': '27dafe2828036f091d63293dce0db0bb148c5172',
                      'file_stats': [
                        {'id': 1, 'path': 'Subs/Canadian.fre.srt', 'length': 137860},
                        {'id': 5, 'path': 'The.Odyssey.2026.1080p.BluRay.x264.AAC5.1-[YTS.GG].mp4', 'length': 3418028733},
                      ],
                    },
                  ));
                }
                preloadUri = options.uri;
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: ''));
              }
              return handler.reject(DioException(requestOptions: options));
            },
          ),
        );

      final provider = TorrServerStreamProvider(
        customDio: dio,
        customTmdbService: TmdbService(dio: dio),
        metadataPollDelay: Duration.zero,
      );
      final res = await provider.resolve(
        tmdbId: 12345,
        title: 'The Odyssey',
        isTv: false,
        year: 2026,
      );

      expect(getCalls, 0);
      expect(preloadUri?.queryParameters['index'], '5');
      expect(res, isNotNull);
      expect(res!.url, 'http://127.0.0.1:8090/stream?link=27dafe2828036f091d63293dce0db0bb148c5172&index=5&play');
    });

    test('prefers well-seeded 1080p H.264 release over x265 HEVC, falling back when H.264 lacks seeds', () async {
      Dio makeDio(List<Map<String, dynamic>> items) => Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              final url = options.uri.toString();
              if (url.contains('api.themoviedb.org')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: {'imdb_id': 'tt8888888'}));
              }
              if (url.contains('/echo')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: 'MatriX.152'));
              }
              if (url.contains('apibay.org')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: items));
              }
              if (url.endsWith('/torrents')) {
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'file_stats': [
                      {'id': 1, 'path': 'Obsession.mp4', 'length': 2000000000},
                    ],
                  },
                ));
              }
              if (options.uri.path.endsWith('/stream')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: ''));
              }
              return handler.reject(DioException(requestOptions: options));
            },
          ),
        );

      final h264Preferred = await TorrServerStreamProvider(
        customDio: makeDio([
          {
            'id': '1',
            'name': 'Obsession 2026 1080p WEB-DL HEVC x265 5.1 BONE',
            'info_hash': 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
            'seeders': '943',
            'size': '1675015818',
            'imdb': 'tt8888888',
          },
          {
            'id': '2',
            'name': 'Obsession.2026.1080p.AMZN.WEB-DL.DDP5.1.H264.MP4-BTM',
            'info_hash': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
            'seeders': '3151',
            'size': '5321218376',
            'imdb': 'tt8888888',
          },
        ]),
        customTmdbService: null,
        metadataPollDelay: Duration.zero,
      ).resolve(tmdbId: 1, title: 'Obsession', isTv: false, year: 2026);

      expect(h264Preferred?.url, contains('bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'));

      final x265Fallback = await TorrServerStreamProvider(
        customDio: makeDio([
          {
            'id': '1',
            'name': 'Obsession 2026 1080p WEB-DL HEVC x265 5.1 BONE',
            'info_hash': 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
            'seeders': '943',
            'size': '1675015818',
            'imdb': 'tt8888888',
          },
          {
            'id': '2',
            'name': 'Obsession.2026.1080p.H264.LowSeeds',
            'info_hash': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
            'seeders': '12',
            'size': '3000000000',
            'imdb': 'tt8888888',
          },
        ]),
        customTmdbService: null,
        metadataPollDelay: Duration.zero,
      ).resolve(tmdbId: 1, title: 'Obsession', isTv: false, year: 2026);

      expect(x265Fallback?.url, contains('aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'));
    });

    test('preloads index=1 to wake GotInfo before stat selects multi-file mp4 at index=4', () async {
      final events = <String>[];
      bool gotInfoComplete = false;

      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              final url = options.uri.toString();
              if (url.contains('api.themoviedb.org')) {
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {'imdb_id': 'tt3385516'},
                ));
              }
              if (url.contains('/echo')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: 'MatriX.152'));
              }
              if (url.contains('apibay.org')) {
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: [
                    {
                      'id': '67534289',
                      'name': 'X-Men.Apocalypse.2016.PROPER.1080p.BluRay.H264.AAC-LAMA[TGx]',
                      'info_hash': '49cc90342e3bd0bd7b167df390b0cee304a7ea46',
                      'seeders': '277',
                      'size': '2948023708',
                      'imdb': 'tt3385516',
                    },
                  ],
                ));
              }
              if (url.endsWith('/torrents')) {
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {'hash': '49cc90342e3bd0bd7b167df390b0cee304a7ea46'},
                ));
              }
              if (options.uri.path.endsWith('/stream')) {
                if (options.uri.queryParameters.containsKey('preload')) {
                  final idx = options.uri.queryParameters['index'];
                  events.add('preload:$idx');
                  gotInfoComplete = true;
                  return handler.resolve(Response(requestOptions: options, statusCode: 200, data: ''));
                }
                if (options.uri.queryParameters.containsKey('stat')) {
                  events.add('stat');
                  return handler.resolve(Response(
                    requestOptions: options,
                    statusCode: 200,
                    data: gotInfoComplete
                        ? {
                            'hash': '49cc90342e3bd0bd7b167df390b0cee304a7ea46',
                            'file_stats': [
                              {'id': 1, 'path': 'NEW upcoming releases by Xclusive.txt', 'length': 71},
                              {'id': 2, 'path': 'Subs/1_English.srt', 'length': 5398},
                              {'id': 4, 'path': 'X-Men.Apocalypse.2016.mp4', 'length': 2947922296},
                            ],
                          }
                        : {},
                  ));
                }
              }
              return handler.reject(DioException(requestOptions: options));
            },
          ),
        );

      final res = await TorrServerStreamProvider(
        customDio: dio,
        customTmdbService: TmdbService(dio: dio),
        metadataPollDelay: Duration.zero,
      ).resolve(tmdbId: 246655, title: 'X-Men: Apocalypse', isTv: false, year: 2016);

      expect(events, ['preload:1', 'stat', 'preload:4']);
      expect(res?.url, 'http://127.0.0.1:8090/stream?link=49cc90342e3bd0bd7b167df390b0cee304a7ea46&index=4&play');
    });

    test('falls back to season pack and picks exact S02E04 file (not S02E01 or largest)', () async {
      final queries = <String>[];
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              final url = options.uri.toString();
              if (url.contains('api.themoviedb.org')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: {'imdb_id': 'tt0903747'}));
              }
              if (url.contains('/echo')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: 'MatriX.152'));
              }
              if (url.contains('eztvx.to')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: {'torrents': []}));
              }
              if (url.contains('apibay.org')) {
                final q = options.uri.queryParameters['q'] ?? '';
                queries.add(q);
                if (q.contains('S02E04')) {
                  return handler.resolve(Response(requestOptions: options, statusCode: 200, data: []));
                }
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: [
                    {
                      'id': '1',
                      'name': 'Breaking Bad S01 Complete 1080p',
                      'info_hash': '1111111111111111111111111111111111111111',
                      'seeders': '999',
                      'size': '15000000000',
                    },
                    {
                      'id': '2',
                      'name': 'Breaking Bad S02 Complete 1080p BluRay x264',
                      'info_hash': 'dddddddddddddddddddddddddddddddddddddddd',
                      'seeders': '420',
                      'size': '19327352832',
                    },
                  ],
                ));
              }
              if (url.endsWith('/torrents')) {
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'hash': 'dddddddddddddddddddddddddddddddddddddddd',
                    'file_stats': [
                      {'id': 1, 'path': 'Breaking Bad S02/Breaking.Bad.S02E01.1080p.mkv', 'length': 1500000000},
                      {'id': 2, 'path': 'Breaking Bad S02/Breaking.Bad.S02E03.1080p.mkv', 'length': 2500000000},
                      {'id': 4, 'path': 'Breaking Bad S02/Breaking.Bad.S02E04.1080p.mkv', 'length': 1400000000},
                    ],
                  },
                ));
              }
              if (options.uri.path.endsWith('/stream')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: ''));
              }
              return handler.reject(DioException(requestOptions: options));
            },
          ),
        );

      final res = await TorrServerStreamProvider(
        customDio: dio,
        customTmdbService: TmdbService(dio: dio),
        metadataPollDelay: Duration.zero,
      ).resolve(tmdbId: 1396, title: 'Breaking Bad', isTv: true, season: 2, episode: 4);

      expect(queries, ['Breaking Bad S02E04', 'Breaking Bad S02']);
      expect(res?.url, 'http://127.0.0.1:8090/stream?link=dddddddddddddddddddddddddddddddddddddddd&index=4&play');
    });

    test('fails closed when pack is missing requested episode or file_stats stay empty', () async {
      Dio makePackDio({required List<dynamic> fileStats}) => Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              final url = options.uri.toString();
              if (url.contains('api.themoviedb.org')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: {'imdb_id': 'tt0903747'}));
              }
              if (url.contains('/echo')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: 'MatriX.152'));
              }
              if (url.contains('eztvx.to')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: {'torrents': []}));
              }
              if (url.contains('apibay.org')) {
                final q = options.uri.queryParameters['q'] ?? '';
                if (q.contains('S02E09')) {
                  return handler.resolve(Response(requestOptions: options, statusCode: 200, data: []));
                }
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: [
                    {
                      'id': '2',
                      'name': 'Breaking Bad S02 Complete 1080p',
                      'info_hash': 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee',
                      'seeders': '300',
                      'size': '15000000000',
                    },
                  ],
                ));
              }
              if (url.endsWith('/torrents')) {
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'hash': 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee',
                    if (fileStats.isNotEmpty) 'file_stats': fileStats,
                  },
                ));
              }
              if (options.uri.path.endsWith('/stream')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: {}));
              }
              return handler.reject(DioException(requestOptions: options));
            },
          ),
        );

      final missingEp = await TorrServerStreamProvider(
        customDio: makePackDio(fileStats: [
          {'id': 1, 'path': 'Breaking.Bad.S02E01.mkv', 'length': 1500000000},
          {'id': 2, 'path': 'Breaking.Bad.S02E02.mkv', 'length': 1500000000},
        ]),
        customTmdbService: null,
        metadataPollDelay: Duration.zero,
      ).resolve(tmdbId: 1396, title: 'Breaking Bad', isTv: true, season: 2, episode: 9);

      final emptyStats = await TorrServerStreamProvider(
        customDio: makePackDio(fileStats: []),
        customTmdbService: null,
        metadataPollDelay: Duration.zero,
      ).resolve(tmdbId: 1396, title: 'Breaking Bad', isTv: true, season: 2, episode: 9);

      expect(missingEp, isNull);
      expect(emptyStats, isNull);
    });

    test('parses Nyaa RSS for anime, rejects Season 1 for Season 2, and selects exact Season 2 episode', () async {
      const rssXml = '''<?xml version="1.0" encoding="UTF-8"?>
<rss xmlns:nyaa="https://nyaa.si/xmlns/nyaa" version="2.0">
  <channel>
    <item>
      <title>[SubsPlease] Jujutsu Kaisen - 04 (1080p) [ABC].mkv</title>
      <nyaa:seeders>950</nyaa:seeders>
      <nyaa:size>1.4 GiB</nyaa:size>
      <nyaa:infoHash>1111111111111111111111111111111111111111</nyaa:infoHash>
    </item>
    <item>
      <title>[SubsPlease] Jujutsu Kaisen S01E04 (1080p).mkv</title>
      <nyaa:seeders>600</nyaa:seeders>
      <nyaa:size>1.2 GiB</nyaa:size>
      <nyaa:infoHash>2222222222222222222222222222222222222222</nyaa:infoHash>
    </item>
    <item>
      <title>[SubsPlease] Jujutsu Kaisen Season 2 - 04 (1080p) [DEF].mkv</title>
      <nyaa:seeders>410</nyaa:seeders>
      <nyaa:size>1.3 GiB</nyaa:size>
      <nyaa:infoHash>ffffffffffffffffffffffffffffffffffffffff</nyaa:infoHash>
    </item>
  </channel>
</rss>''';

      String? capturedNyaaQuery;
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              final url = options.uri.toString();
              if (url.contains('api.themoviedb.org')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: {}));
              }
              if (url.contains('/echo')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: 'MatriX.152'));
              }
              if (url.contains('apibay.org')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: []));
              }
              if (url.contains('nyaa.si')) {
                capturedNyaaQuery = options.uri.queryParameters['q'];
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: rssXml));
              }
              if (url.endsWith('/torrents')) {
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'file_stats': [
                      {'id': 1, 'path': '[SubsPlease] Jujutsu Kaisen Season 2 - 04 (1080p) [DEF].mkv', 'length': 1395864371},
                    ],
                  },
                ));
              }
              if (options.uri.path.endsWith('/stream')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: ''));
              }
              return handler.reject(DioException(requestOptions: options));
            },
          ),
        );

      final res = await TorrServerStreamProvider(
        customDio: dio,
        customTmdbService: null,
        metadataPollDelay: Duration.zero,
      ).resolve(
        tmdbId: 95479,
        title: 'Jujutsu Kaisen',
        isTv: true,
        season: 2,
        episode: 4,
        originalLanguage: 'ja',
      );

      expect(capturedNyaaQuery, 'Jujutsu Kaisen');
      expect(res, isNotNull);
      expect(res!.url, 'http://127.0.0.1:8090/stream?link=ffffffffffffffffffffffffffffffffffffffff&index=1&play');
      expect(res.serverName, contains('410 seeds'));
    });

    test('pickVideoFileId distinguishes seasons and rejects single-file episode mismatch', () {
      final pack = [
        {'id': 1, 'path': 'Season 1/[Group] Show - 04 (1080p).mkv', 'length': 1500000000},
        {'id': 2, 'path': 'Season 2/[Group] Show - 04 (1080p).mkv', 'length': 1400000000},
        {'id': 3, 'path': 'Season 2/[Group] Show - 1080p-05.mkv', 'length': 1400000000},
      ];
      expect(TorrServerStreamProvider.pickVideoFileId(pack, isTv: true, season: 2, episode: 4), 2);
      expect(
        TorrServerStreamProvider.pickVideoFileId(
          [
            {'id': 1, 'path': 'S02/Show - 04.mkv', 'length': 1500000000},
          ],
          isTv: true,
          season: 1,
          episode: 4,
        ),
        isNull,
      );
      expect(
        TorrServerStreamProvider.pickVideoFileId(
          [
            {'id': 1, 'path': 'S01/Show - 04.mkv', 'length': 1500000000},
            {'id': 2, 'path': '[S02] Show - 04.mkv', 'length': 1500000000},
          ],
          isTv: true,
          season: 2,
          episode: 4,
        ),
        2,
      );
      expect(
        TorrServerStreamProvider.pickVideoFileId(
          [
            {'id': 1, 'path': 'Show.S01E03.1080p.mkv', 'length': 1500000000},
          ],
          isTv: true,
          season: 1,
          episode: 4,
        ),
        isNull,
      );
    });

    test('removes added torrent via action=rem when cancelled mid-preload', () async {
      final torrentActions = <String>[];
      final cancelToken = CancelToken();

      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              final url = options.uri.toString();
              if (url.contains('api.themoviedb.org')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: {'imdb_id': 'tt1375666'}));
              }
              if (url.contains('/echo')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: 'MatriX.152'));
              }
              if (url.contains('apibay.org')) {
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: [
                    {
                      'id': '1',
                      'name': 'Inception (2010) 1080p BluRay x264',
                      'info_hash': 'abcdef0123456789abcdef0123456789abcdef01',
                      'seeders': '500',
                      'size': '2000000000',
                      'imdb': 'tt1375666',
                    },
                  ],
                ));
              }
              if (url.endsWith('/torrents')) {
                final data = options.data as Map<String, dynamic>?;
                final action = data?['action']?.toString() ?? '';
                torrentActions.add(action);
                if (action == 'add') {
                  return handler.resolve(Response(
                    requestOptions: options,
                    statusCode: 200,
                    data: {'hash': 'abcdef0123456789abcdef0123456789abcdef01'},
                  ));
                }
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: {}));
              }
              if (options.uri.path.endsWith('/stream')) {
                // Cancel mid-preload as if Tier 1 just won the parallel race.
                cancelToken.cancel('tier1_won');
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: ''));
              }
              return handler.reject(DioException(requestOptions: options));
            },
          ),
        );

      final res = await TorrServerStreamProvider(
        customDio: dio,
        customTmdbService: TmdbService(dio: dio),
        metadataPollDelay: Duration.zero,
      ).resolve(
        tmdbId: 27205,
        title: 'Inception',
        isTv: false,
        year: 2010,
        cancelToken: cancelToken,
      );

      expect(res, isNull);
      expect(torrentActions, ['add', 'rem']);
    });

    test('prefers 720p when seeds < 25, attaches lazy 1080p magnet alternate, and activates on demand', () async {
      final registeredHashes = <String>[];

      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              final url = options.uri.toString();
              if (url.contains('api.themoviedb.org')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: {'imdb_id': 'tt1843230'}));
              }
              if (url.contains('/echo')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: 'MatriX.152'));
              }
              if (url.contains('eztvx.to')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: {'torrents': []}));
              }
              if (url.contains('apibay.org')) {
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: [
                    {
                      'id': '1',
                      'name': 'Once Upon a Time S04E02 1080p BluRay x264',
                      'info_hash': '1111111111111111111111111111111111111111',
                      'seeders': '14',
                      'size': '3543348019', // 3.3 GB
                      'imdb': 'tt1843230',
                    },
                    {
                      'id': '2',
                      'name': 'Once Upon a Time S04E02 720p WEB-DL x264',
                      'info_hash': '2222222222222222222222222222222222222222',
                      'seeders': '9',
                      'size': '1181116006', // 1.1 GB
                      'imdb': 'tt1843230',
                    },
                  ],
                ));
              }
              if (url.endsWith('/torrents')) {
                final data = options.data as Map<String, dynamic>?;
                final link = data?['link']?.toString() ?? '';
                final hash = RegExp(r'btih:([a-fA-F0-9]{40})').firstMatch(link)?.group(1) ?? '';
                if (data?['action'] == 'add') registeredHashes.add(hash);
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'hash': hash,
                    'file_stats': [
                      {'id': 1, 'path': 'Once.Upon.a.Time.S04E02.mkv', 'length': 1181116006},
                    ],
                  },
                ));
              }
              if (options.uri.path.endsWith('/stream')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: ''));
              }
              return handler.reject(DioException(requestOptions: options));
            },
          ),
        );

      final provider = TorrServerStreamProvider(
        customDio: dio,
        customTmdbService: TmdbService(dio: dio),
        metadataPollDelay: Duration.zero,
      );

      final primary = await provider.resolve(
        tmdbId: 39272,
        title: 'Once Upon a Time',
        isTv: true,
        season: 4,
        episode: 2,
      );

      expect(primary, isNotNull);
      expect(primary!.quality, '720p');
      expect(primary.serverName, 'TorrServer (720p • 1.1 GB • 9 seeds)');
      expect(registeredHashes, ['2222222222222222222222222222222222222222']);
      expect(primary.backupSources, hasLength(1));

      final alt = primary.backupSources.first;
      expect(alt.url, startsWith('magnet:?xt=urn:btih:1111111111111111111111111111111111111111'));
      expect(alt.serverName, 'TorrServer (1080p • 3.3 GB • 14 seeds)');

      final activated = await provider.activateMagnet(
        magnetSource: alt,
        displayTitle: 'Once Upon a Time',
        isTv: true,
        season: 4,
        episode: 2,
      );

      expect(activated, isNotNull);
      expect(activated!.url, 'http://127.0.0.1:8090/stream?link=1111111111111111111111111111111111111111&index=1&play');
      expect(activated.serverName, alt.serverName);
      expect(registeredHashes, [
        '2222222222222222222222222222222222222222',
        '1111111111111111111111111111111111111111',
      ]);
    });

    test('resolves Knaben TV season pack, deduplicates overlapping APIBay hash, and injects public trackers', () async {
      String? addedMagnet;
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              final url = options.uri.toString();
              if (url.contains('api.themoviedb.org')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: {'imdb_id': 'tt1843230'}));
              }
              if (url.contains('/echo')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: 'MatriX.152'));
              }
              if (url.contains('eztvx.to')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: {'torrents': []}));
              }
              if (url.contains('apibay.org')) {
                final q = options.uri.queryParameters['q'] ?? '';
                if (q.contains('S04E02')) {
                  return handler.resolve(Response(requestOptions: options, statusCode: 200, data: []));
                }
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: [
                    {
                      'id': '1',
                      'name': 'Once Upon a Time S04 720p BluRay x264',
                      'info_hash': 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
                      'seeders': '12',
                      'size': '14280769536', // 13.3 GB
                      'imdb': '',
                    },
                  ],
                ));
              }
              if (url.contains('api.knaben.org')) {
                final data = options.data as Map<String, dynamic>?;
                final q = data?['query']?.toString() ?? '';
                if (q.contains('S04E02')) {
                  return handler.resolve(Response(requestOptions: options, statusCode: 200, data: {'hits': []}));
                }
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'hits': [
                      {
                        'title': 'Once Upon a Time 2011 S04 720p BluRay x264 [i_c]',
                        'hash': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
                        'seeders': 27,
                        'bytes': 14280769536,
                        'magnetUrl':
                            'magnet:?xt=urn:btih:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA&tr=udp%3A%2F%2Ftracker.opentrackr.org%3A1337%2Fannounce',
                      },
                      {
                        'title': 'Once Upon a Time S04 Complete 1080p WEB-DL',
                        'hash': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
                        'seeders': 12,
                        'bytes': 40802189312, // 38.0 GB
                        'magnetUrl': 'magnet:?xt=urn:btih:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
                      },
                    ],
                  },
                ));
              }
              if (url.endsWith('/torrents')) {
                final data = options.data as Map<String, dynamic>?;
                if (data?['action'] == 'add') {
                  addedMagnet = data?['link']?.toString();
                }
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'hash': 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
                    'file_stats': [
                      {'id': 1, 'path': 'Once.Upon.a.Time.S04E01.720p.mkv', 'length': 600000000},
                      {'id': 2, 'path': 'Once.Upon.a.Time.S04E02.720p.mkv', 'length': 620000000},
                    ],
                  },
                ));
              }
              if (options.uri.path.endsWith('/stream')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: ''));
              }
              return handler.reject(DioException(requestOptions: options));
            },
          ),
        );

      final res = await TorrServerStreamProvider(
        customDio: dio,
        customTmdbService: TmdbService(dio: dio),
        metadataPollDelay: Duration.zero,
      ).resolve(
        tmdbId: 39272,
        title: 'Once Upon a Time',
        isTv: true,
        season: 4,
        episode: 2,
      );

      expect(res, isNotNull);
      expect(res!.url, 'http://127.0.0.1:8090/stream?link=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa&index=2&play');
      expect(res.serverName, 'TorrServer (720p • 13.3 GB • 27 seeds • Pack)');
      // Overlapping hash was deduplicated, leaving only the 38 GB pack in alternates.
      expect(res.backupSources, hasLength(1));
      expect(res.backupSources.first.serverName, 'TorrServer (1080p • 38.0 GB • 12 seeds • Pack)');
      // Existing tracker preserved once, missing trackers injected.
      expect(addedMagnet, isNotNull);
      expect(
        RegExp(Uri.encodeComponent('udp://tracker.opentrackr.org:1337/announce')).allMatches(addedMagnet!).length,
        1,
      );
      expect(addedMagnet, contains(Uri.encodeComponent('udp://open.demonii.com:1337/announce')));
      expect(addedMagnet, contains(Uri.encodeComponent('http://tracker.gbitt.info:80/announce')));
    });

    test('low-seed heavy guard prefers smaller episode and smaller pack when seeds < 10', () async {
      final addedHashes = <String>[];
      var isPackScenario = false;

      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              final url = options.uri.toString();
              if (url.contains('api.themoviedb.org')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: {'imdb_id': 'tt1843230'}));
              }
              if (url.contains('/echo')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: 'MatriX.152'));
              }
              if (url.contains('eztvx.to')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: {'torrents': []}));
              }
              if (url.contains('api.knaben.org')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: {'hits': []}));
              }
              if (url.contains('apibay.org')) {
                final q = options.uri.queryParameters['q'] ?? '';
                if (!isPackScenario) {
                  return handler.resolve(Response(
                    requestOptions: options,
                    statusCode: 200,
                    data: [
                      {
                        'id': '1',
                        'name': 'Once Upon a Time S04E02 1080p BluRay x264',
                        'info_hash': '1111111111111111111111111111111111111111',
                        'seeders': '9',
                        'size': '3543348019', // 3.3 GB > 1.2 GB threshold
                        'imdb': 'tt1843230',
                      },
                      {
                        'id': '2',
                        'name': 'Once Upon a Time S04E02 1080p WEB-DL x264',
                        'info_hash': '2222222222222222222222222222222222222222',
                        'seeders': '6',
                        'size': '943718400', // 900 MB <= 1.2 GB threshold
                        'imdb': 'tt1843230',
                      },
                    ],
                  ));
                }
                if (q.contains('S04E02')) {
                  return handler.resolve(Response(requestOptions: options, statusCode: 200, data: []));
                }
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: [
                    {
                      'id': '3',
                      'name': 'Once Upon a Time S04 1080p BluRay REMUX',
                      'info_hash': '3333333333333333333333333333333333333333',
                      'seeders': '7',
                      'size': '80530636800', // 75 GB > 25 GB threshold
                      'imdb': '',
                    },
                    {
                      'id': '4',
                      'name': 'Once Upon a Time S04 1080p WEB-DL x264',
                      'info_hash': '4444444444444444444444444444444444444444',
                      'seeders': '5',
                      'size': '14280769536', // 13.3 GB <= 25 GB threshold
                      'imdb': '',
                    },
                  ],
                ));
              }
              if (url.endsWith('/torrents')) {
                final data = options.data as Map<String, dynamic>?;
                final link = data?['link']?.toString() ?? '';
                final hash = RegExp(r'btih:([a-fA-F0-9]{40})').firstMatch(link)?.group(1) ?? '';
                if (data?['action'] == 'add') addedHashes.add(hash);
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'hash': hash,
                    'file_stats': [
                      {'id': 1, 'path': 'Once.Upon.a.Time.S04E02.mkv', 'length': 943718400},
                    ],
                  },
                ));
              }
              if (options.uri.path.endsWith('/stream')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: ''));
              }
              return handler.reject(DioException(requestOptions: options));
            },
          ),
        );

      final provider = TorrServerStreamProvider(
        customDio: dio,
        customTmdbService: TmdbService(dio: dio),
        metadataPollDelay: Duration.zero,
      );

      final epRes = await provider.resolve(
        tmdbId: 39272,
        title: 'Once Upon a Time',
        isTv: true,
        season: 4,
        episode: 2,
      );
      expect(epRes, isNotNull);
      expect(epRes!.serverName, 'TorrServer (1080p • 900 MB • 6 seeds)');
      expect(addedHashes.last, '2222222222222222222222222222222222222222');

      isPackScenario = true;
      final packRes = await provider.resolve(
        tmdbId: 39272,
        title: 'Once Upon a Time',
        isTv: true,
        season: 4,
        episode: 2,
      );
      expect(packRes, isNotNull);
      expect(packRes!.serverName, 'TorrServer (1080p • 13.3 GB • 5 seeds • Pack)');
      expect(addedHashes.last, '4444444444444444444444444444444444444444');
    });

    test('synthesized movie magnet appends all 16 public trackers via Knaben', () async {
      String? addedMagnet;
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              final url = options.uri.toString();
              if (url.contains('api.themoviedb.org')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: {'imdb_id': 'tt1375666'}));
              }
              if (url.contains('/echo')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: 'MatriX.152'));
              }
              if (url.contains('apibay.org')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: []));
              }
              if (url.contains('api.knaben.org')) {
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'hits': [
                      {
                        'title': 'Inception (2010) 1080p BRRip x264 -YTS',
                        'hash': 'cccccccccccccccccccccccccccccccccccccccc',
                        'seeders': 100,
                        'bytes': 1932735283,
                      },
                    ],
                  },
                ));
              }
              if (url.endsWith('/torrents')) {
                final data = options.data as Map<String, dynamic>?;
                if (data?['action'] == 'add') addedMagnet = data?['link']?.toString();
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'hash': 'cccccccccccccccccccccccccccccccccccccccc',
                    'file_stats': [
                      {'id': 1, 'path': 'Inception.2010.1080p.mp4', 'length': 1932735283},
                    ],
                  },
                ));
              }
              if (options.uri.path.endsWith('/stream')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: ''));
              }
              return handler.reject(DioException(requestOptions: options));
            },
          ),
        );

      final res = await TorrServerStreamProvider(
        customDio: dio,
        customTmdbService: TmdbService(dio: dio),
        metadataPollDelay: Duration.zero,
      ).resolve(
        tmdbId: 27205,
        title: 'Inception',
        isTv: false,
        year: 2010,
      );

      expect(res, isNotNull);
      expect(res!.serverName, 'TorrServer (1080p • 1.8 GB • 100 seeds)');
      expect(RegExp(r'&tr=').allMatches(addedMagnet!).length, 16);
    });

    test('fetches season packs when single-episode torrents have < 10 seeds and uses Knaben liveSeeders', () async {
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              final url = options.uri.toString();
              if (url.contains('api.themoviedb.org')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: {'imdb_id': 'tt1843230'}));
              }
              if (url.contains('/echo')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: 'MatriX.152'));
              }
              if (url.contains('eztvx.to')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: {'torrents': []}));
              }
              if (url.contains('apibay.org')) {
                final q = options.uri.queryParameters['q'] ?? '';
                if (q.contains('S04E02')) {
                  return handler.resolve(Response(
                    requestOptions: options,
                    statusCode: 200,
                    data: [
                      {
                        'id': '1',
                        'name': 'Once Upon a Time S04E02 720p HDTV x264',
                        'info_hash': 'dddddddddddddddddddddddddddddddddddddddd',
                        'seeders': '3',
                        'size': '900000000',
                        'imdb': 'tt1843230',
                      },
                    ],
                  ));
                }
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: []));
              }
              if (url.contains('api.knaben.org')) {
                final data = options.data as Map<String, dynamic>?;
                final q = data?['query']?.toString() ?? '';
                if (q.contains('S04E02')) {
                  return handler.resolve(Response(requestOptions: options, statusCode: 200, data: {'hits': []}));
                }
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'hits': [
                      {
                        // Cached seeders=12 would fool <10 check, but liveSeeders=8 triggers heavy-pack guard
                        'title': 'Once Upon A Time S04 Season 4 Complete 1080p WEB-DL',
                        'hash': 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee',
                        'seeders': 12,
                        'liveSeeders': 8,
                        'bytes': 40802189312, // 38.0 GB
                      },
                      {
                        // liveSeeders is null -> falls back to seeders=27
                        'title': 'Once Upon a Time 2011 S04 720p BluRay x264 [i_c]',
                        'hash': 'ffffffffffffffffffffffffffffffffffffffff',
                        'seeders': 27,
                        'liveSeeders': null,
                        'bytes': 14280769536, // 13.3 GB
                      },
                    ],
                  },
                ));
              }
              if (url.endsWith('/torrents')) {
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'hash': 'ffffffffffffffffffffffffffffffffffffffff',
                    'file_stats': [
                      {'id': 1, 'path': 'Once.Upon.a.Time.S04E02.720p.mkv', 'length': 620000000},
                    ],
                  },
                ));
              }
              if (options.uri.path.endsWith('/stream')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: ''));
              }
              return handler.reject(DioException(requestOptions: options));
            },
          ),
        );

      final res = await TorrServerStreamProvider(
        customDio: dio,
        customTmdbService: TmdbService(dio: dio),
        metadataPollDelay: Duration.zero,
      ).resolve(
        tmdbId: 39272,
        title: 'Once Upon a Time',
        isTv: true,
        season: 4,
        episode: 2,
      );

      expect(res, isNotNull);
      expect(res!.serverName, 'TorrServer (720p • 13.3 GB • 27 seeds • Pack)');
      expect(res.backupSources.map((b) => b.serverName), containsAll([
        'TorrServer (720p • 858 MB • 3 seeds)',
        'TorrServer (1080p • 38.0 GB • 8 seeds • Pack)',
      ]));
    });

    test('falls through to candidate #2 when candidate #1 season pack has unavailable file_stats', () async {
      final removedHashes = <String>[];
      const deadHash = '1111111111111111111111111111111111111111';
      const workingHash = '2222222222222222222222222222222222222222';

      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              final url = options.uri.toString();
              if (url.contains('api.themoviedb.org')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: {'imdb_id': 'tt1843230'}));
              }
              if (url.contains('/echo')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: 'MatriX.152'));
              }
              if (url.contains('apibay.org') || url.contains('eztvx.to')) {
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: url.contains('eztvx') ? {'torrents': []} : []));
              }
              if (url.contains('api.knaben.org')) {
                final q = (options.data as Map<String, dynamic>?)?['query']?.toString() ?? '';
                if (q.contains('S04E02')) {
                  return handler.resolve(Response(requestOptions: options, statusCode: 200, data: {'hits': []}));
                }
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'hits': [
                      {
                        'title': 'Once Upon a Time 2011 S04 720p BluRay x264 [i_c]',
                        'hash': deadHash,
                        'seeders': 40,
                        'bytes': 14280769536,
                      },
                      {
                        'title': 'Once Upon a Time 2011 S04 1080p BluRay x264-MIXED[rartv]',
                        'hash': workingHash,
                        'seeders': 20,
                        'bytes': 30000000000,
                      },
                    ],
                  },
                ));
              }
              if (url.endsWith('/torrents')) {
                final data = options.data as Map<String, dynamic>?;
                final action = data?['action']?.toString();
                if (action == 'rem') {
                  removedHashes.add(data?['hash']?.toString() ?? '');
                  return handler.resolve(Response(requestOptions: options, statusCode: 200, data: {}));
                }
                final link = data?['link']?.toString() ?? '';
                final activeHash = link.contains(workingHash) ? workingHash : (data?['hash']?.toString() ?? deadHash);
                return handler.resolve(Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: activeHash == workingHash
                      ? {
                          'hash': workingHash,
                          'file_stats': [
                            {'id': 2, 'path': 'once.upon.a.time.s04e02.1080p.mkv', 'length': 3500000000},
                          ],
                        }
                      : {'hash': deadHash},
                ));
              }
              if (options.uri.path.endsWith('/stream')) {
                final link = options.uri.queryParameters['link'] ?? '';
                if (options.uri.queryParameters.containsKey('stat')) {
                  return handler.resolve(Response(
                    requestOptions: options,
                    statusCode: 200,
                    data: {'hash': link},
                  ));
                }
                return handler.resolve(Response(requestOptions: options, statusCode: 200, data: ''));
              }
              return handler.reject(DioException(requestOptions: options));
            },
          ),
        );

      final res = await TorrServerStreamProvider(
        customDio: dio,
        customTmdbService: TmdbService(dio: dio),
        metadataPollDelay: Duration.zero,
      ).resolve(
        tmdbId: 39272,
        title: 'Once Upon a Time',
        isTv: true,
        season: 4,
        episode: 2,
      );

      expect(removedHashes, contains(deadHash));
      expect(res, isNotNull);
      expect(res!.url, contains(workingHash));
      expect(res.url, contains('index=2'));
    });
  });
}
