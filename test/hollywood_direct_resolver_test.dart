import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/features/vod/data/sources/hollywood_direct_resolver.dart';

void main() {
  group('HollywoodDirectResolver Tests', () {
    test('properties and priority are properly configured', () {
      final resolver = HollywoodDirectResolver();
      expect(resolver.id, 'hollywood_direct');
      expect(resolver.name, 'Hollywood Direct CDN');
      expect(resolver.priority, 0);
    });

    test('generates unique randomized device ID or accepts customDeviceId', () {
      final resolver = HollywoodDirectResolver();
      expect(resolver.deviceId, startsWith('86820305'));
      expect(resolver.deviceId.length, 15);

      final custom = HollywoodDirectResolver(customDeviceId: 'custom_device_999');
      expect(custom.deviceId, 'custom_device_999');
    });

    test('resolves movie stream from simulated CDN response', () async {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.path.contains('visitor-login')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'code': 0,
                    'message': 'ok',
                    'data': {
                      'token': 'mock_jwt_token_123',
                      'userId': '12345678',
                    },
                  },
                ),
              );
            }
            if (options.path.contains('subject-api/search')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'code': 0,
                    'message': 'ok',
                    'data': {
                      'items': [
                        {
                          'subjectId': '987654321',
                          'title': 'Inception',
                          'resourceDetectors': [
                            {
                              'downloadUrl':
                                  'https://macdn.example.com/inception_1080p.mp4',
                              'resolutionList': [
                                {
                                  'title': 'Inception_720P',
                                  'resourceLink':
                                      'https://macdn.example.com/inception_720p.mp4',
                                },
                              ],
                            },
                          ],
                        },
                      ],
                    },
                  },
                ),
              );
            }
            if (options.path.contains('subject-api/play-info')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'code': 0,
                    'message': 'ok',
                    'data': {
                      'streams': [
                        {
                          'url':
                              'https://macdn.example.com/inception_master.mp4',
                          'resolutions': '1080,720',
                        },
                      ],
                    },
                  },
                ),
              );
            }
            return handler.reject(
              DioException(
                requestOptions: options,
                error: 'Unknown route',
              ),
            );
          },
        ),
      );

      final resolver = HollywoodDirectResolver(customDio: dio);
      final source = await resolver.resolve(
        tmdbId: 27205,
        title: 'Inception (2010)',
        isTv: false,
      );

      expect(source, isNotNull);
      expect(source!.url, contains('https://macdn.example.com/'));
      expect(source.quality, '1080p');
      expect(source.headers?['User-Agent'], 'ExoPlayerLib/2.19.1');
      expect(source.headers?['Referer'], 'https://www.movieboxpro.app/');
      expect(source.backupSources.length, greaterThanOrEqualTo(1));
    });

    test('resolves TV series episode with season and episode numbers', () async {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.path.contains('visitor-login')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'code': 0,
                    'message': 'ok',
                    'data': {
                      'token': 'mock_jwt_token_123',
                      'userId': '12345678',
                    },
                  },
                ),
              );
            }
            if (options.path.contains('subject-api/search')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'code': 0,
                    'message': 'ok',
                    'data': {
                      'items': [
                        {
                          'subjectId': '555666777',
                          'title': 'Breaking Bad',
                        },
                      ],
                    },
                  },
                ),
              );
            }
            if (options.path.contains('subject-api/resource/v2')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'code': 0,
                    'message': 'ok',
                    'data': {
                      'list': [
                        {
                          'downloadUrl':
                              'https://macdn.example.com/breaking_bad_s01e01.mp4',
                          'resolution': '1080',
                        },
                      ],
                    },
                  },
                ),
              );
            }
            if (options.path.contains('subject-api/play-info')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'code': 0,
                    'message': 'ok',
                    'data': {
                      'streams': [],
                    },
                  },
                ),
              );
            }
            return handler.reject(
              DioException(
                requestOptions: options,
                error: 'Unknown route',
              ),
            );
          },
        ),
      );

      final resolver = HollywoodDirectResolver(customDio: dio);
      final source = await resolver.resolve(
        tmdbId: 1396,
        title: 'Breaking Bad',
        isTv: true,
        season: 1,
        episode: 1,
      );

      expect(source, isNotNull);
      expect(source!.url, 'https://macdn.example.com/breaking_bad_s01e01.mp4');
      expect(source.serverName, contains('S1E1'));
    });

    test('returns null when cancelToken is cancelled', () async {
      final dio = Dio();
      final cancelToken = CancelToken()..cancel('User navigated away');

      final resolver = HollywoodDirectResolver(customDio: dio);
      final source = await resolver.resolve(
        tmdbId: 550,
        title: 'Fight Club',
        isTv: false,
        cancelToken: cancelToken,
      );

      expect(source, isNull);
    });

    test('disambiguates between movies with same title and picks correct release year', () async {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.path.contains('visitor-login')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'code': 0,
                    'message': 'ok',
                    'data': {'token': 'mock_token'},
                  },
                ),
              );
            }
            if (options.path.contains('subject-api/search')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'code': 0,
                    'message': 'ok',
                    'data': {
                      'items': [
                        {
                          'subjectId': '1989_movie_id',
                          'title': 'Collision Course',
                          'releaseDate': '1989-04-27',
                          'resourceDetectors': [
                            {
                              'downloadUrl': 'https://macdn.example.com/collision_1989.mp4',
                            },
                          ],
                        },
                        {
                          'subjectId': '2026_movie_id',
                          'title': 'Collision Course',
                          'releaseDate': '2026-10-30',
                          'resourceDetectors': [
                            {
                              'downloadUrl': 'https://macdn.example.com/collision_2026.mp4',
                            },
                          ],
                        },
                      ],
                    },
                  },
                ),
              );
            }
            return handler.reject(
              DioException(requestOptions: options, error: 'Unknown route'),
            );
          },
        ),
      );

      final resolver = HollywoodDirectResolver(customDio: dio);
      final source = await resolver.resolve(
        tmdbId: 1571955,
        title: 'Collision Course',
        isTv: false,
        year: 2026,
      );

      expect(source, isNotNull);
      // Must pick the 2026 stream, NOT the 1989 stream!
      expect(source!.url, 'https://macdn.example.com/collision_2026.mp4');
    });

    test('rejects unrelated search candidates below threshold (e.g. animation fallback)', () async {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.path.contains('visitor-login')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'code': 0,
                    'message': 'ok',
                    'data': {'token': 'mock_token'},
                  },
                ),
              );
            }
            if (options.path.contains('subject-api/search')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'code': 0,
                    'message': 'ok',
                    'data': {
                      'items': [
                        {
                          'subjectId': 'unrelated_anim_id',
                          'title': 'A Greyhound of a Girl',
                          'releaseDate': '2023-11-23',
                          'resourceDetectors': [
                            {
                              'downloadUrl': 'https://macdn.example.com/greyhound_anim.mp4',
                            },
                          ],
                        },
                      ],
                    },
                  },
                ),
              );
            }
            return handler.reject(
              DioException(requestOptions: options, error: 'Unknown route'),
            );
          },
        ),
      );

      final resolver = HollywoodDirectResolver(customDio: dio);
      final source = await resolver.resolve(
        tmdbId: 1813355,
        title: 'A Story of Derry',
        isTv: false,
        year: 2026,
      );

      // Must be rejected (null), rather than playing the random animation movie!
      expect(source, isNull);
    });

    test('rejects A BAG OF TROUBLE and MPW fight shows via strict containment and sports blacklist', () async {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.path.contains('visitor-login')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'code': 0,
                    'message': 'ok',
                    'data': {'token': 'mock_token'},
                  },
                ),
              );
            }
            if (options.path.contains('subject-api/search')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'code': 0,
                    'message': 'ok',
                    'data': {
                      'items': [
                        {
                          'subjectId': 'nollywood_id',
                          'title': 'A BAG OF TROUBLE',
                          'releaseDate': '2026-10-01',
                          'resourceDetectors': [
                            {'downloadUrl': 'https://macdn.example.com/bag_of_trouble.mp4'},
                          ],
                        },
                      ],
                    },
                  },
                ),
              );
            }
            return handler.reject(
              DioException(requestOptions: options, error: 'Unknown route'),
            );
          },
        ),
      );

      final resolver = HollywoodDirectResolver(customDio: dio);
      final source = await resolver.resolve(
        tmdbId: 1813355,
        title: 'A Story of Derry',
        isTv: false,
        year: 2026,
      );

      // Must be rejected (null) - African comedy must NEVER play for A Story of Derry!
      expect(source, isNull);
    });

    test('prioritizes clean original English release over [Hindi] dubbed candidate', () async {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.path.contains('visitor-login')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'code': 0,
                    'message': 'ok',
                    'data': {'token': 'mock_token'},
                  },
                ),
              );
            }
            if (options.path.contains('subject-api/search')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'code': 0,
                    'message': 'ok',
                    'data': {
                      'items': [
                        {
                          'subjectId': 'hindi_verity',
                          'title': 'Verity [Hindi]',
                          'releaseDate': '2026-10-02',
                          'duration': 6840,
                          'resourceDetectors': [
                            {'downloadUrl': 'https://macdn.example.com/hindi_stream.mp4'},
                          ],
                        },
                        {
                          'subjectId': 'english_verity',
                          'title': 'Verity',
                          'releaseDate': '2026-10-02',
                          'duration': 7020,
                          'resourceDetectors': [
                            {'downloadUrl': 'https://macdn.example.com/english_stream.mp4'},
                          ],
                        },
                      ],
                    },
                  },
                ),
              );
            }
            return handler.reject(
              DioException(requestOptions: options, error: 'Unknown route'),
            );
          },
        ),
      );

      final resolver = HollywoodDirectResolver(customDio: dio);
      final source = await resolver.resolve(
        tmdbId: 1283515,
        title: 'Verity',
        isTv: false,
        year: 2026,
        originalLanguage: 'en',
      );

      expect(source, isNotNull);
      expect(source!.url, 'https://macdn.example.com/english_stream.mp4');
    });
  });
}
