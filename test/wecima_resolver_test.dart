import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/features/vod/data/sources/cyberlocker_extractors.dart';
import 'package:nova_iptv/features/vod/data/sources/wecima_resolver.dart';

void main() {
  group('WecimaResolver Tests', () {
    test('Non-Arabic queries return null immediately without network calls', () async {
      int requestCount = 0;
      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requestCount++;
            return handler.next(options);
          },
        ),
      );

      final resolver = WecimaResolver(dio: dio);
      final result = await resolver.resolve(title: 'Breaking Bad');

      expect(result, isNull);
      expect(requestCount, equals(0));
    });

    test('Parses WeCima search results with complex noise, ads & multiple cards', () async {
      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final uri = Uri.decodeFull(options.uri.toString());

            if (uri.contains('/search?s=') || uri.contains('search.php')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '''
                    <header>
                      <nav>
                        <a href="https://weciema.net/movies">افلام عربي</a>
                        <a href="https://weciema.net/series">مسلسلات</a>
                        <a href="https://weciema.net/contact">اتصل بنا</a>
                      </nav>
                    </header>
                    <div class="ads-banner">
                      <a href="https://sponsor.com/click">إعلان ممول</a>
                    </div>
                    <div class="shows-container">
                      <!-- Irrelevant card -->
                      <a href="https://weciema.net/watch/فيلم-الفيل-الأزرق" title="فيلم الفيل الأزرق">
                        <strong class="hasyear">الفيل الأزرق</strong>
                      </a>
                      <!-- Target card with noisy qualifiers -->
                      <a href="https://weciema.net/watch/فيلم-ولاد-رزق-3" title="مشاهدة وتحميل فيلم ولاد رزق 3 القاضية 2024 بجودة عالية 1080p">
                        <strong class="hasyear">ولاد رزق 3</strong>
                      </a>
                      <!-- Partial match card -->
                      <a href="https://weciema.net/watch/فيلم-ولاد-العم" title="فيلم ولاد العم">
                        <strong class="hasyear">ولاد العم</strong>
                      </a>
                    </div>
                  ''',
                ),
              );
            }

            if (uri.contains('/watch/فيلم-ولاد-رزق-3')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '''
                    <div class="player">
                      <iframe src="https://uqload.to/embed-test1234.html"></iframe>
                    </div>
                  ''',
                ),
              );
            }

            if (uri.contains('uqload.to')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '''
                    <script>
                      var player = new Clappr.Player({
                        sources: ["https://cdn.uqload.to/stream/1234.mp4"]
                      });
                    </script>
                  ''',
                ),
              );
            }

            return handler.reject(
              DioException(
                requestOptions: options,
                error: 'Not found: $uri',
                type: DioExceptionType.badResponse,
              ),
            );
          },
        ),
      );

      final resolver = WecimaResolver(
        dio: dio,
        cyberlockerResolver: UniversalCyberlockerResolver(
          customUqload: UqloadExtractor(customDio: dio),
        ),
      );

      final stream = await resolver.resolve(title: 'ولاد رزق 3');
      expect(stream, isNotNull);
      expect(stream!.url, equals('https://cdn.uqload.to/stream/1234.mp4'));
      expect(stream.serverName, contains('Uqload'));
    });

    test('Rejects search results when card title similarity is below match threshold', () async {
      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: '''
                  <div class="shows-container">
                    <a href="https://weciema.net/watch/فيلم-كازابلانكا" title="فيلم كازابلانكا">
                      <strong class="hasyear">كازابلانكا</strong>
                    </a>
                  </div>
                ''',
              ),
            );
          },
        ),
      );

      final resolver = WecimaResolver(dio: dio);
      // Querying for a completely different movie: "الحريفة"
      final stream = await resolver.resolve(title: 'الحريفة');
      expect(stream, isNull);
    });

    test('Navigates TV series episode page using exact digit boundary', () async {
      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final uri = Uri.decodeFull(options.uri.toString());

            if (uri.contains('/search?s=') || uri.contains('search.php')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '''
                    <div class="shows-container">
                      <a href="https://weciema.net/series/مسلسل-زهور-الدم" title="مسلسل زهور الدم">
                        <strong class="hasyear">مسلسل زهور الدم</strong>
                      </a>
                    </div>
                  ''',
                ),
              );
            }

            if (uri.contains('/series/')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '''
                    <div class="episodes-list">
                      <a href="https://weciema.net/episode/مسلسل-زهور-الدم-الحلقة-81">الحلقة 81</a>
                      <a href="https://weciema.net/episode/مسلسل-زهور-الدم-الحلقة-1">الحلقة 1</a>
                      <a href="https://weciema.net/episode/مسلسل-زهور-الدم-الحلقة-11">الحلقة 11</a>
                      <a href="https://weciema.net/episode/مسلسل-زهور-الدم-الحلقة-101">الحلقة 101</a>
                    </div>
                  ''',
                ),
              );
            }

            if (uri.contains('/episode/مسلسل-زهور-الدم-الحلقة-1') && !uri.contains('-11') && !uri.contains('-101')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '''
                    <div class="player">
                      <iframe src="https://vidmoly.to/embed-molly99.html"></iframe>
                    </div>
                  ''',
                ),
              );
            }

            if (uri.contains('vidmoly.to')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '''
                    <script>
                      var sources = [{file: "https://molycdn.com/hls/live99.m3u8"}];
                    </script>
                  ''',
                ),
              );
            }

            return handler.reject(
              DioException(
                requestOptions: options,
                error: 'Not found: $uri',
                type: DioExceptionType.badResponse,
              ),
            );
          },
        ),
      );

      final resolver = WecimaResolver(
        dio: dio,
        cyberlockerResolver: UniversalCyberlockerResolver(
          customVidmoly: VidmolyExtractor(customDio: dio),
        ),
      );

      final stream = await resolver.resolve(
        title: 'زهور الدم',
        isTv: true,
        season: 1,
        episode: 1,
      );

      expect(stream, isNotNull);
      expect(stream!.url, equals('https://molycdn.com/hls/live99.m3u8'));
      expect(stream.serverName, contains('Vidmoly'));
    });

    test('Returns null gracefully on network failure or timeout', () async {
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

      final resolver = WecimaResolver(dio: dio);
      final stream = await resolver.resolve(title: 'الحشاشين');
      expect(stream, isNull);
    });

    test('Uses arabicTitle when primary title is English', () async {
      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final uri = options.uri.toString();
            if (uri.contains('/search.php?keywords=') && uri.contains(Uri.encodeComponent('المدينة البعيدة'))) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '''
                    <html><body>
                      <a href="https://weciema.net/watch/مسلسل-المدينة-البعيدة-حلقة-1" title="مسلسل المدينة البعيدة الحلقة 1 مترجم">مسلسل المدينة البعيدة</a>
                    </body></html>
                  ''',
                ),
              );
            }
            if (uri.contains('/watch/')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '''
                    <html><body>
                      <video><source src="https://cdn.weciema.net/faraway_ep1.mp4"></video>
                    </body></html>
                  ''',
                ),
              );
            }
            return handler.reject(DioException(requestOptions: options, type: DioExceptionType.badResponse));
          },
        ),
      );

      final resolver = WecimaResolver(dio: dio);
      final stream = await resolver.resolve(
        title: 'Far Away',
        arabicTitle: 'المدينة البعيدة',
        preferSubbed: true,
      );
      expect(stream, isNotNull);
      expect(stream!.url, 'https://cdn.weciema.net/faraway_ep1.mp4');
    });
  });
}
