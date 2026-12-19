import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/features/vod/data/sources/cyberlocker_extractors.dart';

void main() {
  group('Cyberlocker Extractors Tests', () {
    test('UqloadExtractor extracts direct MP4 URL from simulated HTML', () async {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: '''
                  <html>
                  <head><title>Uqload Player</title></head>
                  <body>
                  <script>
                    var player = new Clappr.Player({
                      sources: ["https://m24.uqload.to/e01/video.mp4"],
                      poster: "https://m24.uqload.to/poster.jpg"
                    });
                  </script>
                  </body>
                  </html>
                ''',
              ),
            );
          },
        ),
      );

      final extractor = UqloadExtractor(customDio: dio);
      final source = await extractor.extract('https://uqload.to/embed-test123.html');

      expect(source, isNotNull);
      expect(source!.url, 'https://m24.uqload.to/e01/video.mp4');
      expect(source.quality, '1080p');
      expect(source.headers?['Referer'], 'https://uqload.to/embed-test123.html');
    });

    test('VidmolyExtractor extracts direct HLS URL from inline script', () async {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: '''
                  <html>
                  <body>
                  <script>
                    var options = {
                      file: "https://stream.vidmoly.to/hls/master.m3u8"
                    };
                  </script>
                  </body>
                  </html>
                ''',
              ),
            );
          },
        ),
      );

      final extractor = VidmolyExtractor(customDio: dio);
      final source = await extractor.extract('https://vidmoly.to/embed-xyz.html');

      expect(source, isNotNull);
      expect(source!.url, 'https://stream.vidmoly.to/hls/master.m3u8');
      expect(source.headers?['Referer'], 'https://vidmoly.to/embed-xyz.html');
    });

    test('StreamwishExtractor extracts HLS from packed JS response', () async {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: '''
                  <html>
                  <body>
                  <script>
                  eval(function(p,a,c,k,e,d){while(c--)if(k[c])p=p.replace(new RegExp('\\\\b'+c.toString(a)+'\\\\b','g'),k[c]);return p}('b 0="1://2.3/4.5";',6,6,'file|https|swcdn|example|master|m3u8'.split('|')));
                  </script>
                  </body>
                  </html>
                ''',
              ),
            );
          },
        ),
      );

      final extractor = StreamwishExtractor(customDio: dio);
      final source = await extractor.extract('https://streamwish.to/e/mockwish');

      expect(source, isNotNull);
      expect(source!.url, 'https://swcdn.example/master.m3u8');
      expect(source.headers?['Referer'], 'https://streamwish.to/e/mockwish');
    });

    test('DoodstreamExtractor extracts direct stream via pass_md5', () async {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.path.contains('/pass_md5/')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: 'https://video-delivery.dood.to/stream_token_12345',
                ),
              );
            }
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: '''
                  <html>
                  <body>
                  <script>
                    \$.get('/pass_md5/random_token_abc', function(data) {
                      makePlayer(data);
                    });
                  </script>
                  </body>
                  </html>
                ''',
              ),
            );
          },
        ),
      );

      final extractor = DoodstreamExtractor(customDio: dio);
      final source = await extractor.extract('https://dood.to/e/abcd1234');

      expect(source, isNotNull);
      expect(source!.url, startsWith('https://video-delivery.dood.to/stream_token_12345'));
    });

    test('MiravdExtractor extracts direct HLS URL from packed JS', () async {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: '''
                  <html>
                  <body>
                  <script>
                    eval(function(p,a,c,k,e,d){while(c--)if(k[c])p=p.replace(new RegExp('\\\\b'+c.toString(a)+'\\\\b','g'),k[c]);return p}('f("0").setup({sources:[{1:"2://3.4.5/6/7.8"}]});',9,9,'vplayer|file|https|s3|grzcdn|com|hls|master|m3u8'.split('|')));
                  </script>
                  </body>
                  </html>
                ''',
              ),
            );
          },
        ),
      );

      final extractor = MiravdExtractor(customDio: dio);
      final source = await extractor.extract('https://miravd.com/embed-3x5mhrabr2qz.html');

      expect(source, isNotNull);
      expect(source!.url, 'https://s3.grzcdn.com/hls/master.m3u8');
      expect(source.quality, '1080p');
    });

    test('MiravdExtractor unwraps .urlset master playlist into direct child playlist', () async {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.uri.toString().contains('.urlset')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '''
#EXTM3U
#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=1110195,RESOLUTION=1280x720
https://s3.grzcdn.com/hls/hash123/index-v1-a1.m3u8
''',
                ),
              );
            }
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: '''
                  <html><body><script>
                    eval(function(p,a,c,k,e,d){while(c--)if(k[c])p=p.replace(new RegExp('\\\\b'+c.toString(a)+'\\\\b','g'),k[c]);return p}('f("0").setup({sources:[{1:"2://3.4.5/6/,7,.8/9.a"}]});',11,11,'vplayer|file|https|s3|grzcdn|com|hls|hash123|urlset|master|m3u8'.split('|')));
                  </script></body></html>
                ''',
              ),
            );
          },
        ),
      );

      final extractor = MiravdExtractor(customDio: dio);
      final source = await extractor.extract('https://miravd.com/embed-3x5mhrabr2qz.html');

      expect(source, isNotNull);
      expect(source!.url, 'https://s3.grzcdn.com/hls/hash123/index-v1-a1.m3u8');
      expect(source.headers?['Referer'], 'https://miravd.com/');
    });

    test('UniversalCyberlockerResolver routes URL according to host', () async {
      final resolver = UniversalCyberlockerResolver();

      expect(resolver.canHandle('https://uqload.to/embed-123.html'), isTrue);
      expect(resolver.canHandle('https://vidmoly.me/embed-abc.html'), isTrue);
      expect(resolver.canHandle('https://streamwish.to/e/456'), isTrue);
      expect(resolver.canHandle('https://dood.to/e/xyz'), isTrue);
      expect(resolver.canHandle('https://miravd.com/embed-test.html'), isTrue);
      expect(resolver.canHandle('https://miravid.club/e/test'), isTrue);
      expect(resolver.canHandle('https://unknownhost.com/video'), isFalse);
    });

    test('TurkishArabDramaResolver blocks Hollywood English titles to preserve Western fast paths', () async {
      final resolver = TurkishArabDramaResolver();

      // Western Hollywood English title must return null immediately
      final westernResult = await resolver.resolve(
        tmdbId: 557,
        title: 'Spider-Man',
        isTv: false,
      );
      expect(westernResult, isNull);

      final avatarResult = await resolver.resolve(
        tmdbId: 19995,
        title: 'Avatar: The Way of Water',
        isTv: false,
      );
      expect(avatarResult, isNull);
    });

    test('Extractors return null gracefully on network failure or cancellation', () async {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            return handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.connectionTimeout,
              ),
            );
          },
        ),
      );

      final uqload = UqloadExtractor(customDio: dio);
      final res = await uqload.extract('https://uqload.to/embed-fail.html');
      expect(res, isNull);
    });
  });
}
