import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/features/vod/data/sources/stremio_http_resolver.dart';
import 'package:nova_iptv/features/vod/data/sources/tmdb_service.dart';

class MockTmdbService extends TmdbService {
  final String? mockImdbId;
  MockTmdbService({this.mockImdbId});

  @override
  Future<String?> getImdbId(int tmdbId, {required bool isTv}) async {
    return mockImdbId;
  }
}

void main() {
  group('StremioHttpResolver Tests', () {
    test('Resolves direct HTTP stream with IMDb ID and parses quality & backups', () async {
      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final uri = options.uri.toString();
            if (uri.contains('/stream/series/tt0434665:1:1.json')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'streams': [
                      {
                        'name': 'MediaFusion 1080p',
                        'title': 'Bleach S01E01 1080p Dual Audio.mkv',
                        'url': 'https://stream.fastcdn.io/bleach_s1e1_1080p.mp4',
                      },
                      {
                        'name': 'MediaFusion 720p',
                        'title': 'Bleach S01E01 720p.mkv',
                        'url': 'https://stream.fastcdn.io/bleach_s1e1_720p.mp4',
                      },
                    ],
                  },
                ),
              );
            }
            return handler.reject(
              DioException(
                requestOptions: options,
                error: 'Not found',
                type: DioExceptionType.badResponse,
              ),
            );
          },
        ),
      );

      final resolver = StremioHttpResolver(
        customDio: dio,
        customTmdbService: MockTmdbService(mockImdbId: 'tt0434665'),
        customAddons: ['https://mediafusion.elfhosted.com'],
      );

      final result = await resolver.resolve(
        tmdbId: 30984,
        title: 'Bleach',
        isTv: true,
        season: 1,
        episode: 1,
      );

      expect(result, isNotNull);
      expect(result!.url, equals('https://stream.fastcdn.io/bleach_s1e1_1080p.mp4'));
      expect(result.quality, equals('1080p'));
      expect(result.backupSources.length, equals(1));
      expect(result.backupSources.first.url, equals('https://stream.fastcdn.io/bleach_s1e1_720p.mp4'));
    });

    test('Falls back to tmdb: prefix when IMDb ID is not found', () async {
      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final uri = options.uri.toString();
            if (uri.contains('/stream/movie/tmdb:550.json')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'streams': [
                      {
                        'title': 'Fight Club 1080p',
                        'url': 'https://stream.fastcdn.io/fight_club.m3u8',
                      },
                    ],
                  },
                ),
              );
            }
            return handler.reject(
              DioException(
                requestOptions: options,
                error: 'Not found',
                type: DioExceptionType.badResponse,
              ),
            );
          },
        ),
      );

      final resolver = StremioHttpResolver(
        customDio: dio,
        customTmdbService: MockTmdbService(mockImdbId: null),
        customAddons: ['https://mediafusion.elfhosted.com'],
      );

      final result = await resolver.resolve(
        tmdbId: 550,
        title: 'Fight Club',
        isTv: false,
      );

      expect(result, isNotNull);
      expect(result!.url, equals('https://stream.fastcdn.io/fight_club.m3u8'));
    });

    test('Extracts external Arabic subtitles when available in stream metadata', () async {
      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final uri = options.uri.toString();
            if (uri.contains('/stream/movie/tt1375666.json')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'streams': [
                      {
                        'title': 'Inception 4K UHD',
                        'url': 'https://stream.fastcdn.io/inception.mp4',
                        'subtitles': [
                          {
                            'lang': 'ar',
                            'url': 'https://subtitles.org/inception_ar.vtt',
                          },
                          {
                            'lang': 'fr',
                            'url': 'https://subtitles.org/inception_fr.vtt',
                          },
                        ],
                      },
                    ],
                  },
                ),
              );
            }
            return handler.reject(
              DioException(
                requestOptions: options,
                error: 'Not found',
                type: DioExceptionType.badResponse,
              ),
            );
          },
        ),
      );

      final resolver = StremioHttpResolver(
        customDio: dio,
        customTmdbService: MockTmdbService(mockImdbId: 'tt1375666'),
        customAddons: ['https://mediafusion.elfhosted.com'],
      );

      final result = await resolver.resolve(
        tmdbId: 27205,
        title: 'Inception',
        isTv: false,
      );

      expect(result, isNotNull);
      expect(result!.quality, equals('4K'));
      expect(result.subtitleUrl, equals('https://subtitles.org/inception_ar.vtt'));
    });

    test('Ignores P2P torrent streams without HTTP urls', () async {
      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'streams': [
                    {
                      'name': 'Torrent P2P',
                      'title': 'Bleach [1080p].mkv',
                      'infoHash': '090ca6a19e2ea614a5bafde4d7bbbe11b8603d85',
                    },
                  ],
                },
              ),
            );
          },
        ),
      );

      final resolver = StremioHttpResolver(
        customDio: dio,
        customTmdbService: MockTmdbService(mockImdbId: 'tt0434665'),
        customAddons: ['https://mediafusion.elfhosted.com'],
      );

      final result = await resolver.resolve(
        tmdbId: 30984,
        title: 'Bleach',
        isTv: true,
        season: 1,
        episode: 1,
      );

      expect(result, isNull);
    });

    test('Returns null gracefully on network timeout or cancellation', () async {
      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            return handler.reject(
              DioException(
                requestOptions: options,
                error: 'Network Timeout',
                type: DioExceptionType.connectionTimeout,
              ),
            );
          },
        ),
      );

      final resolver = StremioHttpResolver(
        customDio: dio,
        customTmdbService: MockTmdbService(mockImdbId: 'tt0434665'),
        customAddons: ['https://mediafusion.elfhosted.com'],
      );

      final result = await resolver.resolve(
        tmdbId: 30984,
        title: 'Bleach',
        isTv: true,
        season: 1,
        episode: 1,
      );

      expect(result, isNull);
    });

    test('Prioritizes clean original audio stream over Hindi dubbed stream when originalLanguage is en', () async {
      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'streams': [
                    {
                      'name': 'MediaFusion Hindi',
                      'title': 'Verity 2026 1080p Hindi Clean Audio.mp4',
                      'url': 'https://stream.fastcdn.io/verity_hindi_1080p.mp4',
                    },
                    {
                      'name': 'Torrentio 1080p',
                      'title': 'Verity 2026 1080p WEB-DL DDP5.1.mkv',
                      'url': 'https://stream.fastcdn.io/verity_original_1080p.mp4',
                    },
                  ],
                },
              ),
            );
          },
        ),
      );

      final resolver = StremioHttpResolver(
        customDio: dio,
        customTmdbService: MockTmdbService(mockImdbId: 'tt1283515'),
        customAddons: ['https://addon.example.com'],
      );

      final result = await resolver.resolve(
        tmdbId: 1283515,
        title: 'Verity',
        isTv: false,
        originalLanguage: 'en',
      );

      expect(result, isNotNull);
      expect(result!.url, equals('https://stream.fastcdn.io/verity_original_1080p.mp4'));
      expect(result.backupSources.first.url, equals('https://stream.fastcdn.io/verity_hindi_1080p.mp4'));
    });

    test('Prioritizes Arabic subtitle over earlier English subtitle and ignores arm/far codes', () async {
      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'streams': [
                    {
                      'name': 'Torrentio 1080p',
                      'title': 'Movie 2026 1080p WEB-DL',
                      'url': 'https://stream.fastcdn.io/movie_1080p.mp4',
                      'subtitles': [
                        {'lang': 'arm', 'url': 'https://subs.test/armenian.srt'},
                        {'lang': 'far', 'url': 'https://subs.test/farsi.srt'},
                        {'lang': 'eng', 'url': 'https://subs.test/english.srt'},
                        {'lang': 'ara', 'url': 'https://subs.test/arabic.srt'},
                      ],
                    },
                  ],
                },
              ),
            );
          },
        ),
      );

      final resolver = StremioHttpResolver(
        customDio: dio,
        customTmdbService: MockTmdbService(mockImdbId: 'tt1234567'),
        customAddons: ['https://addon.example.com'],
      );

      final result = await resolver.resolve(tmdbId: 1234567, title: 'Movie', isTv: false);
      expect(result, isNotNull);
      expect(result!.subtitleUrl, 'https://subs.test/arabic.srt');
    });

    test('Forwards behaviorHints.proxyHeaders.request headers and prepends STREMIO_ADDONS env addons', () async {
      final addons = StremioHttpResolver.resolveDefaultAddons(
        envAddons: 'https://custom.debrid.addon/, https://nuviostreams.hayd.uk',
      );
      expect(addons.first, 'https://custom.debrid.addon');
      expect(addons, containsAll(['https://webstreamr.hayd.uk', 'https://nuviostreams.hayd.uk']));
      expect(addons.where((a) => a == 'https://nuviostreams.hayd.uk').length, 1);

      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'streams': [
                    {
                      'name': 'WebStreamr 1080p',
                      'title': 'Inception 2010 1080p',
                      'url': 'https://proxy.example.com/inception.m3u8',
                      'behaviorHints': {
                        'notWebReady': true,
                        'proxyHeaders': {
                          'request': {
                            'Referer': 'https://embed.host/',
                            'Origin': 'https://embed.host',
                          },
                        },
                      },
                    },
                  ],
                },
              ),
            );
          },
        ),
      );

      final resolver = StremioHttpResolver(
        customDio: dio,
        customTmdbService: MockTmdbService(mockImdbId: 'tt1375666'),
        customAddons: ['https://webstreamr.hayd.uk'],
      );

      final result = await resolver.resolve(tmdbId: 27205, title: 'Inception', isTv: false);
      expect(result, isNotNull);
      expect(result!.headers?['Referer'], 'https://embed.host/');
      expect(result.headers?['Origin'], 'https://embed.host');
      expect(result.headers?['User-Agent'], isNotNull);
    });
  });
}
