import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/features/vod/data/models/tmdb_media_item.dart';
import 'package:nova_iptv/features/vod/data/sources/stream_provider_config.dart';
import 'package:nova_iptv/features/vod/data/sources/tmdb_service.dart';

void main() {
  group('Movies & Series Language and Flow Tests', () {
    test('Turkish and Arabic series are correctly classified for community stream resolution', () {
      // 1. Turkish Drama
      const turkishShow = TmdbMediaItem(
        id: 219290,
        title: 'Kan Çiçekleri',
        overview: '',
        rating: 8.5,
        releaseDate: '2023',
        isMovie: false,
        originalLanguage: 'tr',
      );
      expect(turkishShow.isTurkish, isTrue);
      expect(turkishShow.isArabic, isFalse);

      // 2. Arabic Series (Arabic characters in title)
      const arabicShow = TmdbMediaItem(
        id: 90674,
        title: 'رأفت الهجان',
        overview: '',
        rating: 9.1,
        releaseDate: '1988',
        isMovie: false,
        originalLanguage: 'ar',
      );
      expect(arabicShow.isArabic, isTrue);

      // 3. Western Series
      const westernShow = TmdbMediaItem(
        id: 1399,
        title: 'Game of Thrones',
        overview: '',
        rating: 9.3,
        releaseDate: '2011',
        isMovie: false,
        originalLanguage: 'en',
      );
      expect(westernShow.isTurkish, isFalse);
      expect(westernShow.isArabic, isFalse);
    });

    test('StreamProviderConfig generates accurate embed URLs for Turkish and Arabic TV episodes', () {
      final providers = StreamProviderConfig.defaultProviders;

      // Test AnyEmbed
      final anyEmbed = providers.firstWhere((p) => p.id == 'anyembed');
      final anyEmbedTvUrl = anyEmbed.buildTvUrl(219290, 1, 5);
      expect(anyEmbedTvUrl, 'https://anyembed.xyz/embed/tmdb-tv-219290-1-5');

      // Test VidLink
      final vidlink = providers.firstWhere((p) => p.id == 'vidlink');
      final vidlinkTvUrl = vidlink.buildTvUrl(219290, 1, 5);
      expect(vidlinkTvUrl, 'https://vidlink.pro/tv/219290/1/5');

      // Test MultiEmbed
      final multiembed = providers.firstWhere((p) => p.id == 'multiembed');
      final multiembedTvUrl = multiembed.buildTvUrl(90674, 2, 10);
      expect(multiembedTvUrl, 'https://multiembed.mov/?video_id=90674&tmdb=1&s=2&e=10');
    });

    test('TmdbService dynamically resolves Arabic translations for foreign and Turkish series', () async {
      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.uri.toString().contains('/translations')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'id': 219290,
                    'translations': [
                      {
                        'iso_639_1': 'ar',
                        'data': {'name': 'زهور الدم'},
                      },
                    ],
                  },
                ),
              );
            }
            return handler.reject(DioException(requestOptions: options));
          },
        ),
      );

      final tmdbService = TmdbService(dio: dio);
      final arabicTitle = await tmdbService.getArabicTitle(219290, isTv: true);
      expect(arabicTitle, 'زهور الدم');
    });
  });
}
