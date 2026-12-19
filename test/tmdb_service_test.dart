import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/features/vod/data/sources/tmdb_service.dart';

void main() {
  group('TmdbService', () {
    test('parses trending lists skipping malformed items and rethrows network errors', () async {
      bool shouldFail = false;
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              if (shouldFail) {
                return handler.reject(DioException(requestOptions: options, type: DioExceptionType.connectionError));
              }
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'results': [
                      {'id': 1, 'title': 'Dune', 'vote_average': 8.1, 'release_date': '2021-10-22', 'backdrop_path': '/bd.jpg'},
                      {'id': 'bad-id', 'title': 'Broken Item'},
                      {'title': 'Missing Id'},
                    ],
                  },
                ),
              );
            },
          ),
        );

      final service = TmdbService(dio: dio);
      final movies = await service.getTrendingMovies();
      expect(movies.length, 1);
      expect(movies.first.title, 'Dune');
      expect(movies.first.backdropUrl, 'https://image.tmdb.org/t/p/w1280/bd.jpg');

      final shows = await service.getTrendingTvSeries();
      expect(shows.length, 1);

      shouldFail = true;
      await expectLater(service.getTrendingMovies(), throwsA(isA<DioException>()));
      await expectLater(service.getTurkishDrama(), throwsA(isA<DioException>()));
    });

    test('getMediaDetails parses US digital release and caches results', () async {
      int calls = 0;
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              calls++;
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'runtime': 148,
                    'status': 'Released',
                    'original_language': 'en',
                    'release_dates': {
                      'results': [
                        {
                          'iso_3166_1': 'GB',
                          'release_dates': [
                            {'type': 4, 'release_date': '2026-01-01T00:00:00Z'},
                          ],
                        },
                        {
                          'iso_3166_1': 'US',
                          'release_dates': [
                            {'type': 3, 'release_date': '2025-11-01T00:00:00Z'},
                            {'type': 4, 'release_date': '2025-12-10T00:00:00Z'},
                          ],
                        },
                      ],
                    },
                  },
                ),
              );
            },
          ),
        );

      final service = TmdbService(dio: dio);
      final first = await service.getMediaDetails(550, isTv: false);
      final second = await service.getMediaDetails(550, isTv: false);

      expect(first.runtime, 148);
      expect(first.digitalReleaseDate, '2025-12-10');
      expect(second, first);
      expect(calls, 1);
    });

    test('getVerifiedAliases does not cache on failure and caches on success', () async {
      bool failAliases = true;
      int altCalls = 0;
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              final url = options.uri.toString();
              if (url.contains('alternative_titles')) {
                altCalls++;
                if (failAliases) {
                  return handler.reject(DioException(requestOptions: options, type: DioExceptionType.connectionTimeout));
                }
                return handler.resolve(
                  Response(
                    requestOptions: options,
                    statusCode: 200,
                    data: {
                      'titles': [
                        {'title': 'Fight Club Alt'},
                      ],
                    },
                  ),
                );
              }
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'translations': [
                      {
                        'iso_639_1': 'ar',
                        'data': {'title': 'نادي القتال'},
                      },
                    ],
                  },
                ),
              );
            },
          ),
        );

      final service = TmdbService(dio: dio);
      final partial = await service.getVerifiedAliases(550, isTv: false, primaryTitle: 'Fight Club');
      expect(partial, {'Fight Club'});

      failAliases = false;
      final full = await service.getVerifiedAliases(550, isTv: false, primaryTitle: 'Fight Club');
      expect(full, containsAll(['Fight Club', 'Fight Club Alt', 'نادي القتال']));
      expect(altCalls, 2);

      // Cached on success
      await service.getVerifiedAliases(550, isTv: false, primaryTitle: 'Fight Club');
      expect(altCalls, 2);
    });

    test('searchMedia filters out person results and caches season count and episodes', () async {
      int seasonCalls = 0;
      int epCalls = 0;
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              final url = options.uri.toString();
              if (url.contains('/search/multi')) {
                return handler.resolve(
                  Response(
                    requestOptions: options,
                    statusCode: 200,
                    data: {
                      'results': [
                        {'id': 1, 'media_type': 'person', 'name': 'Actor'},
                        {'id': 2, 'media_type': 'movie', 'title': 'Matrix'},
                        {'id': 3, 'media_type': 'tv', 'name': 'Dark'},
                      ],
                    },
                  ),
                );
              }
              if (url.contains('/season/')) {
                epCalls++;
                return handler.resolve(
                  Response(
                    requestOptions: options,
                    statusCode: 200,
                    data: {
                      'episodes': [
                        {'id': 10, 'episode_number': 1, 'season_number': 1, 'name': 'Secrets'},
                      ],
                    },
                  ),
                );
              }
              seasonCalls++;
              return handler.resolve(
                Response(requestOptions: options, statusCode: 200, data: {'number_of_seasons': 3}),
              );
            },
          ),
        );

      final service = TmdbService(dio: dio);
      final search = await service.searchMedia('Matrix');
      expect(search.map((e) => e.title).toList(), ['Matrix', 'Dark']);

      expect(await service.getTvShowSeasonCount(70523), 3);
      expect(await service.getTvShowSeasonCount(70523), 3);
      expect(seasonCalls, 1);

      final eps = await service.getTvSeasonEpisodes(70523, 1);
      expect(eps.single.name, 'Secrets');
      await service.getTvSeasonEpisodes(70523, 1);
      expect(epCalls, 1);
    });
  });
}
