import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/features/vod/data/models/tmdb_media_item.dart';
import 'package:nova_iptv/features/vod/data/sources/community_stream_resolver.dart';
import 'package:nova_iptv/features/vod/data/sources/cyberlocker_extractors.dart';
import 'package:nova_iptv/features/vod/data/sources/hollywood_direct_resolver.dart';
import 'package:nova_iptv/features/vod/data/sources/media_verifier.dart';
import 'package:nova_iptv/features/vod/data/sources/open_subtitles_service.dart';
import 'package:nova_iptv/features/vod/data/sources/packer_js_unpacker.dart';
import 'package:nova_iptv/features/vod/data/sources/stream_health_checker.dart';
import 'package:nova_iptv/features/vod/data/sources/stream_provider_config.dart';
import 'package:nova_iptv/features/vod/domain/models/stream_source.dart';

void main() {
  group('PackerJsUnpacker Tests', () {
    test('detects packed javascript accurately', () {
      const packedJs =
          "eval(function(p,a,c,k,e,d){return p}('0 1',2,2,'hello|world'.split('|')))";
      const plainJs = "var a = 'hello';";

      expect(PackerJsUnpacker.isPacked(packedJs), isTrue);
      expect(PackerJsUnpacker.isPacked(plainJs), isFalse);
    });

    test('correctly unpacks obfuscated javascript tokens', () {
      // Packed code for: 'var video = "https://cdn.example.com/master.m3u8";'
      const packedJs =
          "eval(function(p,a,c,k,e,d){return p}('var 0 = \"1\";',2,2,'video|https://cdn.example.com/master.m3u8'.split('|')))";

      final unpacked = PackerJsUnpacker.unpack(packedJs);
      expect(unpacked, contains('var video = "https://cdn.example.com/master.m3u8";'));
    });

    test('extracts direct m3u8 stream URL from packed script', () {
      const packedJs =
          "eval(function(p,a,c,k,e,d){return p}('sources: [{file: \"1\"}]',2,2,'file|https://server.vidmoly.me/hls/test.m3u8'.split('|')))";

      final mediaUrl = PackerJsUnpacker.extractMediaUrl(packedJs);
      expect(mediaUrl, 'https://server.vidmoly.me/hls/test.m3u8');
    });

    test('extracts direct m3u8 from plain text without packing', () {
      const plainHtml = '''
        <html>
          <body>
            <script>
              var player = jwplayer("vplayer").setup({
                file: "https://edge.streamwish.to/hls/master.m3u8",
                width: "100%"
              });
            </script>
          </body>
        </html>
      ''';

      final mediaUrl = PackerJsUnpacker.extractMediaUrl(plainHtml);
      expect(mediaUrl, 'https://edge.streamwish.to/hls/master.m3u8');
    });
  });

  group('OpenSubtitles Data Model Tests', () {
    test('correctly maps language codes to human-readable names', () {
      const itemAra = SubtitleItem(
        id: '1',
        url: 'https://subs.strem.io/ara.vtt',
        lang: 'ara',
      );
      const itemEng = SubtitleItem(
        id: '2',
        url: 'https://subs.strem.io/eng.vtt',
        lang: 'eng',
      );
      const itemTur = SubtitleItem(
        id: '3',
        url: 'https://subs.strem.io/tur.vtt',
        lang: 'tur',
      );

      expect(itemAra.languageName, contains('Arabic'));
      expect(itemEng.languageName, 'English');
      expect(itemTur.languageName, contains('Turkish'));
    });
  });

  group('CommunityStreamResolver & StreamProviderConfig Tests', () {
    test('StreamProviderConfig formats AnyEmbed TV and Movie URLs correctly', () {
      final anyEmbed = StreamProviderConfig.defaultProviders
          .firstWhere((p) => p.id == 'anyembed');
      final tvUrl = anyEmbed.buildTvUrl(550, 1, 2);
      expect(tvUrl, 'https://anyembed.xyz/embed/tmdb-tv-550-1-2');

      final movieUrl = anyEmbed.buildMovieUrl(550);
      expect(movieUrl, 'https://anyembed.xyz/embed/tmdb-movie-550');
    });

    test('CommunityStreamResolver cancels cleanly with CancelToken', () async {
      final resolver = CommunityStreamResolver();
      final cancelToken = CancelToken();
      cancelToken.cancel('User navigated away');

      final result = await resolver.resolveStream(
        title: 'المؤسس عثمان',
        isTv: true,
        episode: 1,
        cancelToken: cancelToken,
      );

      expect(result, isNull);
    });
  });

  group('Media Classification & Ad Filter Tests', () {
    test('TmdbMediaItem correctly flags Arabic & Turkish media', () {
      final xLarge = TmdbMediaItem.fromJson(
        {
          'id': 103376,
          'title': 'X-Large',
          'original_title': 'إكس لارج',
          'original_language': 'ar',
          'overview': 'Comedy movie',
          'release_date': '2011-11-03',
          'vote_average': 7.2,
          'genre_ids': [35],
        },
        isMovie: true,
      );

      final kanCicekleri = TmdbMediaItem.fromJson(
        {
          'id': 215902,
          'name': 'Kan Çiçekleri',
          'original_name': 'Kan Çiçekleri',
          'original_language': 'tr',
          'overview': 'Drama series',
          'first_air_date': '2022-12-05',
          'vote_average': 8.0,
          'genre_ids': [18],
        },
        isMovie: false,
      );

      final inception = TmdbMediaItem.fromJson(
        {
          'id': 27205,
          'title': 'Inception',
          'original_title': 'Inception',
          'original_language': 'en',
          'overview': 'Sci-fi movie',
          'release_date': '2010-07-15',
          'vote_average': 8.4,
          'genre_ids': [878],
        },
        isMovie: true,
      );

      expect(xLarge.isArabic, isTrue);
      expect(xLarge.isTurkish, isFalse);
      expect(xLarge.preferredArabicTitle, 'إكس لارج');

      expect(kanCicekleri.isTurkish, isTrue);
      expect(kanCicekleri.isArabic, isFalse);

      expect(inception.isArabic, isFalse);
      expect(inception.isTurkish, isFalse);
    });

    test('HollywoodDirectResolver rejects Arabic titles immediately', () async {
      final resolver = HollywoodDirectResolver();
      final res = await resolver.resolve(
        tmdbId: 103376,
        title: 'إكس لارج',
        isTv: false,
      );
      expect(res, isNull);
    });

    test('StreamHealthChecker blocks promotional ad videos by small size or url', () async {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                headers: Headers.fromMap({
                  'content-type': ['video/mp4'],
                  'content-length': ['824720'], // 824 KB MovieBox update promo
                }),
              ),
            );
          },
        ),
      );

      final checker = StreamHealthChecker(customDio: dio);
      const fakeAdSource = StreamSource(
        url: 'https://macdn.example.com/other/2026/promo.mp4',
        serverName: 'Hollywood Direct',
        quality: '1080p',
      );

      final health = await checker.check(fakeAdSource);
      expect(health.isValid, isFalse);
    });

    test('StreamHealthChecker accepts 206 Range fallback MP4 when Content-Range total >= 20MB and rejects small total', () async {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.method == 'HEAD') {
              return handler.resolve(Response(requestOptions: options, statusCode: 405));
            }
            final totalSize = options.uri.path.contains('small') ? '500000' : '1500000000';
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 206,
                headers: Headers.fromMap({
                  'content-type': ['video/mp4'],
                  'content-length': ['1025'],
                  'content-range': ['bytes 0-1024/$totalSize'],
                }),
              ),
            );
          },
        ),
      );

      final checker = StreamHealthChecker(customDio: dio);
      final validHealth = await checker.check(const StreamSource(
        url: 'https://cdn.example.com/movies/feature_1080p.mp4',
        serverName: 'CDN',
      ));
      expect(validHealth.isValid, isTrue);

      final smallHealth = await checker.check(const StreamSource(
        url: 'https://cdn.example.com/movies/small_clip.mp4',
        serverName: 'CDN',
      ));
      expect(smallHealth.isValid, isFalse);
    });

    test('StreamHealthChecker probes .m3u8 directly with GET Range without sending HEAD', () async {
      int headCalls = 0;
      int getCalls = 0;
      String? rangeHeader;

      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.method == 'HEAD') {
              headCalls++;
            } else if (options.method == 'GET') {
              getCalls++;
              rangeHeader = options.headers['Range']?.toString();
            }
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 206,
                headers: Headers.fromMap({
                  'content-type': ['application/vnd.apple.mpegurl'],
                }),
              ),
            );
          },
        ),
      );

      final checker = StreamHealthChecker(customDio: dio);
      final health = await checker.check(const StreamSource(
        url: 'https://i-cdn-0.hetka452fer.com/stream2/index.m3u8',
        serverName: 'MultiEmbed Native',
      ));

      expect(headCalls, 0);
      expect(getCalls, 1);
      expect(rangeHeader, 'bytes=0-1024');
      expect(health.isValid, isTrue);
    });

    test('HollywoodDirectResolver accepts valid streams under cdnThrottleLevel 1 while filtering /other/ and short promos', () async {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final path = options.uri.path;
            if (path.endsWith('/visitor-login')) {
              return handler.resolve(Response(
                requestOptions: options,
                statusCode: 200,
                data: {'data': {'token': 'test-token'}},
              ));
            }
            if (path.endsWith('/search')) {
              return handler.resolve(Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'data': {
                    'items': [
                      {
                        'subjectId': '1339713',
                        'title': 'Obsession',
                        'releaseDate': '2026-04-22',
                        'duration': 6540,
                      },
                    ],
                  },
                },
              ));
            }
            if (path.endsWith('/play-info')) {
              return handler.resolve(Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'data': {
                    'cdnThrottleLevel': 1,
                    'streams': [
                      {'url': 'https://cdn.example.com/other/promo.mp4', 'duration': 6540, 'size': 800000000},
                      {'url': 'https://cdn.example.com/trailer.mp4', 'duration': 120, 'size': 30000000},
                      {'url': 'https://macdn.example.com/obsession_1080p.mp4', 'duration': 6540, 'size': 900000000},
                    ],
                  },
                },
              ));
            }
            return handler.reject(DioException(requestOptions: options, type: DioExceptionType.badResponse));
          },
        ),
      );

      final resolver = HollywoodDirectResolver(customDio: dio);
      final source = await resolver.resolve(
        tmdbId: 1339713,
        title: 'Obsession',
        isTv: false,
        year: 2026,
        expectedRuntimeMinutes: 109,
        originalLanguage: 'en',
      );

      expect(source, isNotNull);
      expect(source!.url, 'https://macdn.example.com/obsession_1080p.mp4');
    });

    test('MediaVerifier allows TV titles ending in e and parenthetical words like (Digital)/(Free)', () {
      expect(
        MediaVerifier.hasMismatchedLanguageMarker(
          candidateTitle: 'Inception (Digital) (Free) (Japan)',
          combinedContext: 'Inception (Digital) (Free) (Japan)',
          validAliases: {'Inception'},
          originalLanguage: 'en',
        ),
        isFalse,
      );

      final verification = MediaVerifier.verifyCandidate(
        candidateTitle: 'Squid Game',
        fullContext: '2021-09-17',
        validAliases: {'Squid Game'},
        isTv: true,
        episode: 1,
        originalLanguage: 'ko',
      );
      expect(verification.isAccepted, isTrue);
    });

    test('StreamHealthChecker rejects text/html .m3u8 error pages and reads ResponseBody stream without full buffering',
        () async {
      ResponseType? capturedType;
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              capturedType = options.responseType;
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  headers: Headers.fromMap({
                    'content-type': ['text/html; charset=utf-8'],
                  }),
                  data: ResponseBody.fromBytes(
                    Uint8List.fromList('<html><body>Cloudflare</body></html>'.codeUnits),
                    200,
                  ),
                ),
              );
            },
          ),
        );

      final checker = StreamHealthChecker(customDio: dio);
      final health = await checker.check(const StreamSource(
        url: 'https://cdn.example.com/playlist/index.m3u8',
        serverName: 'Bad M3U8',
      ));

      expect(capturedType, ResponseType.stream);
      expect(health.isValid, isFalse);
    });

    test('TurkishArabDramaResolver skips Western/German titles with umlauts or cedillas', () async {
      final resolver = TurkishArabDramaResolver();
      final res = await resolver.resolve(
        tmdbId: 100,
        title: 'Brüno & Façade',
        isTv: false,
        originalLanguage: 'en',
      );
      expect(res, isNull);
    });
  });
}

