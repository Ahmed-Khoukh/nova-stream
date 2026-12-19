import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/features/vod/data/sources/community_stream_resolver.dart';
import 'package:nova_iptv/features/vod/data/sources/cyberlocker_extractors.dart';
import 'package:nova_iptv/features/vod/data/sources/tmdb_service.dart';
import 'package:nova_iptv/features/vod/data/sources/wecima_resolver.dart';
import 'package:nova_iptv/features/vod/domain/models/stream_source.dart';

void main() {
  group('CommunityStreamResolver Tests', () {
    test('instantiates with custom or default Dio client', () {
      final resolver = CommunityStreamResolver();
      expect(resolver, isNotNull);
    });

    test('cleanly handles unknown titles without crashing', () async {
      final resolver = CommunityStreamResolver();
      final result = await resolver.resolveStream(
        title: 'NonExistentMediaTitle123456789',
        isTv: false,
      );
      expect(result, isNull);
    });

    test('Falls back to WecimaResolver when previous scrapers do not find streams', () async {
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
                      <a href="https://weciema.net/watch/فيلم-العارف" title="فيلم العارف 2021">العارف</a>
                    </div>
                  ''',
                ),
              );
            }
            if (uri.contains('/watch/')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '<iframe src="https://uqload.to/embed-alaref.html"></iframe>',
                ),
              );
            }
            if (uri.contains('uqload.to')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: 'sources: ["https://cdn.uqload.to/stream/alaref.mp4"]',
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

      final customWecima = WecimaResolver(
        dio: dio,
        cyberlockerResolver: UniversalCyberlockerResolver(
          customUqload: UqloadExtractor(customDio: dio),
        ),
      );

      final resolver = CommunityStreamResolver(
        dio: dio,
        customWecimaResolver: customWecima,
      );

      final stream = await resolver.resolveStream(
        title: 'العارف',
        isTv: false,
      );

      expect(stream, isNotNull);
      expect(stream!.url, equals('https://cdn.uqload.to/stream/alaref.mp4'));
    });

    test('Akwam extracts direct MP4 video link despite noisy navigation & multi-card search', () async {
      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final uri = Uri.decodeFull(options.uri.toString());
            if (uri.contains('/search?q=')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '''
                    <nav>
                      <a href="https://akwam.ss/">الرئيسية</a>
                      <a href="https://akwam.ss/movies">افلام</a>
                      <a href="https://akwam.ss/series">مسلسلات</a>
                    </nav>
                    <div class="widget-body">
                      <div class="entry-box">
                        <a href="https://akwam.ss/movie/999/فيلم-إكس-لارج">فيلم إكس لارج</a>
                      </div>
                      <div class="entry-box">
                        <a href="https://akwam.ss/movie/11064/مستر-إكس">مشاهدة وتحميل فيلم مستر إكس 2023 بجودة عالية 1080p</a>
                      </div>
                      <div class="entry-box">
                        <a href="https://akwam.ss/movie/888/فيلم-إكس-من">فيلم إكس من</a>
                      </div>
                    </div>
                  ''',
                ),
              );
            }
            if (uri.contains('/movie/11064/')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '<a href="https://akwam.ss/watch/178834/11064/مستر-إكس">مشاهدة</a>',
                ),
              );
            }
            if (uri.contains('/watch/178834/')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '<video><source src="https://s205d1.downet.net/download/123/Mr.Ex.mp4"></video>',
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

      final resolver = CommunityStreamResolver(dio: dio);
      final stream = await resolver.resolveStream(
        title: 'مستر إكس',
        isTv: false,
      );

      expect(stream, isNotNull);
      expect(stream!.url, 'https://s205d1.downet.net/download/123/Mr.Ex.mp4');
      expect(stream.serverName, contains('Akwam'));
    });

    test('Akwam selects exact match 2011 Egyptian movie "إكس لارج" over competing 2020 movie "نحس إكس لارج"', () async {
      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final uri = Uri.decodeFull(options.uri.toString());
            if (uri.contains('/search?q=')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '''
                    <div class="entry-box">
                      <a href="https://akwam.ss/movie/1756/نحس-إكس-لارج" class="box"><img alt="نحس إكس لارج"/></a>
                      <h3 class="entry-title"><a href="https://akwam.ss/movie/1756/نحس-إكس-لارج">نحس إكس لارج</a></h3>
                      <span class="badge">2020</span>
                    </div>
                    <div class="entry-box">
                      <a href="https://akwam.ss/movie/355/إكس-لارج" class="box"><img alt="إكس لارج"/></a>
                      <h3 class="entry-title"><a href="https://akwam.ss/movie/355/إكس-لارج">إكس لارج</a></h3>
                      <span class="badge">2011</span>
                    </div>
                  ''',
                ),
              );
            }
            if (uri.contains('/movie/355/')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '<a href="https://akwam.ss/watch/867/355/إكس-لارج">مشاهدة</a>',
                ),
              );
            }
            if (uri.contains('/watch/867/')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '<video src="https://s301d5.downet.net/download/123/X.Large.WEB-DL.720p.AKWAM.mp4" type="video/mp4"></video>',
                ),
              );
            }
            if (uri.contains('/movie/1756/')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '<a href="https://akwam.ss/watch/999/1756/نحس-إكس-لارج">مشاهدة</a>',
                ),
              );
            }
            if (uri.contains('/watch/999/')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '<video src="https://s301d5.downet.net/download/wrong/Nahs.X.Large.mp4" type="video/mp4"></video>',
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

      final resolver = CommunityStreamResolver(dio: dio);
      final stream = await resolver.resolveStream(
        title: 'X-Large',
        originalTitle: 'إكس لارج',
        arabicTitle: 'اكس لارج',
        year: 2011,
        isTv: false,
      );

      expect(stream, isNotNull);
      expect(stream!.url, 'https://s301d5.downet.net/download/123/X.Large.WEB-DL.720p.AKWAM.mp4');
      expect(stream.url, isNot(contains('Nahs')));
      expect(stream.serverName, contains('Akwam Direct'));
    });

    test('ArabSeed resolves direct cyberlocker stream from multi-result search', () async {
      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final uri = Uri.decodeFull(options.uri.toString());
            // Akwam fails to simulate fallback to ArabSeed
            if (uri.contains('akwam')) {
              return handler.reject(
                DioException(
                  requestOptions: options,
                  error: 'Akwam Down',
                  type: DioExceptionType.badResponse,
                ),
              );
            }

            if (uri.contains('arabseed') && uri.contains('/search?q=')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '''
                    <div class="MovieBlocks">
                      <div class="BlockItem">
                        <a href="https://m.arabseed.show/watch/فيلم-الفيل-الأزرق">الفيل الأزرق</a>
                      </div>
                      <div class="BlockItem">
                        <a href="https://m.arabseed.show/watch/فيلم-تاج">فيلم تاج 2023 بجودة HD</a>
                      </div>
                    </div>
                  ''',
                ),
              );
            }

            if (uri.contains('/watch/فيلم-تاج')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '<iframe src="https://vidmoly.to/embed-tag99.html"></iframe>',
                ),
              );
            }

            if (uri.contains('vidmoly.to')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: 'sources = [{file: "https://molycdn.com/hls/tag.m3u8"}];',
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

      final resolver = CommunityStreamResolver(dio: dio);
      final stream = await resolver.resolveStream(
        title: 'تاج',
        isTv: false,
      );

      expect(stream, isNotNull);
      expect(stream!.url, 'https://molycdn.com/hls/tag.m3u8');
      expect(stream.serverName, contains('Vidmoly'));
    });

    test('unwrapUrlset unwraps Nginx comma .urlset master playlists into direct child playlists with miravd headers', () async {
      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.uri.toString().contains('.urlset/master.m3u8')) {
              // Verify headers for grzcdn
              expect(options.headers['Referer'], 'https://miravd.com/');
              expect(options.headers['Origin'], 'https://miravd.com');
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '''
#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=1110509,RESOLUTION=1280x720
https://s6.grzcdn.com/hls/test_hash_123/index-v1-a1.m3u8
                  ''',
                ),
              );
            }
            return handler.reject(DioException(requestOptions: options));
          },
        ),
      );

      final resolver = CommunityStreamResolver(dio: dio);
      const rawSource = StreamSource(
        url: 'https://s6.grzcdn.com/hls/,test_hash_123,.urlset/master.m3u8',
        serverName: 'Qesset',
        quality: '1080p',
      );

      final unwrapped = await resolver.unwrapUrlset(rawSource);
      expect(unwrapped.url, 'https://s6.grzcdn.com/hls/test_hash_123/index-v1-a1.m3u8');
      expect(unwrapped.headers?['Referer'], 'https://miravd.com/');
      expect(unwrapped.headers?['Origin'], 'https://miravd.com');
    });

    test('unwrapUrlset synthesizes child playlist when master playlist HTTP request fails', () async {
      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            return handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.connectionError,
                error: 'Network failure',
              ),
            );
          },
        ),
      );

      final resolver = CommunityStreamResolver(dio: dio);
      const rawSource = StreamSource(
        url: 'https://s6.grzcdn.com/hls/,fallback_hash_999,.urlset/master.m3u8',
        serverName: 'Qesset',
        quality: '1080p',
      );

      final unwrapped = await resolver.unwrapUrlset(rawSource);
      // Synthesized fallback removes comma delimiters and produces direct child playlist
      expect(unwrapped.url, 'https://s6.grzcdn.com/hls/fallback_hash_999/index-v1-a1.m3u8');
      expect(unwrapped.headers?['Referer'], 'https://miravd.com/');
    });

    test('unwrapUrlset unwraps multi-rate prefix_,l,n,h,.urlset into highest bandwidth child playlist with turkvearab headers', () async {
      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.uri.toString().contains('.urlset')) {
              expect(options.headers['Referer'], 'https://v.turkvearab.com/');
              expect(options.headers['Origin'], 'https://v.turkvearab.com');
              const body = '''#EXTM3U
#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=388802,RESOLUTION=640x360
https://trkarb-plus1-lij.artrk.online/hls2/03/00000/8tnfspd02pai_l/index-v1-a1.m3u8?token=xyz
#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=641219,RESOLUTION=852x480
https://trkarb-plus1-lij.artrk.online/hls2/03/00000/8tnfspd02pai_n/index-v1-a1.m3u8?token=xyz
#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=1465725,RESOLUTION=1280x720
https://trkarb-plus1-lij.artrk.online/hls2/03/00000/8tnfspd02pai_h/index-v1-a1.m3u8?token=xyz
''';
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: body,
                ),
              );
            }
            return handler.reject(
              DioException(
                requestOptions: options,
                error: 'Unexpected URI',
              ),
            );
          },
        ),
      );

      final resolver = CommunityStreamResolver(dio: dio);
      const rawSource = StreamSource(
        url: 'https://trkarb-plus1-lij.artrk.online/hls2/03/00000/8tnfspd02pai_,l,n,h,.urlset/master.m3u8?token=xyz',
        serverName: 'Qesset Arab HD',
        quality: '1080p',
      );

      final unwrapped = await resolver.unwrapUrlset(rawSource);
      // Primary URL must be the highest bandwidth stream (1280x720 _h)
      expect(unwrapped.url, 'https://trkarb-plus1-lij.artrk.online/hls2/03/00000/8tnfspd02pai_h/index-v1-a1.m3u8?token=xyz');
      expect(unwrapped.headers?['Referer'], 'https://v.turkvearab.com/');
      expect(unwrapped.headers?['Origin'], 'https://v.turkvearab.com');
      expect(unwrapped.backupSources.length, 2);
      expect(unwrapped.backupSources.first.url, 'https://trkarb-plus1-lij.artrk.online/hls2/03/00000/8tnfspd02pai_n/index-v1-a1.m3u8?token=xyz');
    });

    test('TmdbService dynamically resolves Arabic translations without hardcoded dictionaries', () async {
      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.uri.toString().contains('/translations')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'id': 274556,
                    'translations': [
                      {
                        'iso_639_1': 'en',
                        'data': {'name': 'Far Away'},
                      },
                      {
                        'iso_639_1': 'ar',
                        'data': {'name': 'المدينة البعيدة'},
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
      final arabicTitle = await tmdbService.getArabicTitle(274556, isTv: true);
      expect(arabicTitle, 'المدينة البعيدة');
    });

    test('ArabSeed resolves relative /watch/ links cleanly', () async {
      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final url = options.uri.toString();
            if (url.contains('m.arabseed.show/search')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '''
                    <html><body>
                      <a class="post" href="/watch/فيلم-تاج" title="فيلم تاج">فيلم تاج</a>
                    </body></html>
                  ''',
                ),
              );
            }
            if (url == 'https://m.arabseed.show/watch/%D9%81%D9%8A%D9%84%D9%85-%D8%AA%D8%A7%D8%AC' ||
                url == 'https://m.arabseed.show/watch/فيلم-تاج') {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '<video><source src="https://cdn.arabseed.test/tag.mp4"></video>',
                ),
              );
            }
            return handler.reject(DioException(requestOptions: options, type: DioExceptionType.badResponse));
          },
        ),
      );

      final resolver = CommunityStreamResolver(dio: dio);
      final stream = await resolver.resolveStream(title: 'تاج');
      expect(stream, isNotNull);
      expect(stream!.url, 'https://cdn.arabseed.test/tag.mp4');
    });

    test('Qesset rejects dubbed-only Turkish show when preferSubbed is true', () async {
      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final url = options.uri.toString();
            if (url.contains('qesset.net/?s=')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '''
                    <html><body>
                      <a href="https://qesset.net/series/زهور-الدم-مدبلج/" title="مسلسل زهور الدم المدبلج">زهور الدم مدبلج</a>
                    </body></html>
                  ''',
                ),
              );
            }
            return handler.reject(DioException(requestOptions: options, type: DioExceptionType.badResponse));
          },
        ),
      );

      final resolver = CommunityStreamResolver(dio: dio);
      final stream = await resolver.resolveStream(
        title: 'زهور الدم',
        isTv: true,
        episode: 1,
        isTurkish: true,
      );
      expect(stream, isNull);
    });

    test('Qesset selects مترجم original voice as primary and attaches مدبلج as dubbed alternate', () async {
      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final url = Uri.decodeFull(options.uri.toString());
            if (url.contains('qesset.net/?s=')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '''
                    <html><body>
                      <a href="https://qesset.net/series/زهور-الدم-مدبلج/" title="مسلسل زهور الدم مدبلج">زهور الدم مدبلج</a>
                      <a href="https://qesset.net/series/زهور-الدم-مترجم/" title="مسلسل زهور الدم مترجم">زهور الدم مترجم</a>
                    </body></html>
                  ''',
                ),
              );
            }
            if (url.contains('/series/زهور-الدم-مترجم')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '<a href="https://qesset.net/episode/orig-1/" title="الحلقة 1 مترجم">الحلقة 1</a>',
                ),
              );
            }
            if (url.contains('/series/زهور-الدم-مدبلج')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '<a href="https://qesset.net/episode/dub-1/" title="الحلقة 1 مدبلج">الحلقة 1</a>',
                ),
              );
            }
            if (url.contains('/episode/orig-1/')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: 'file:"https://cdn.qesset.test/orig_ep1.m3u8"',
                ),
              );
            }
            if (url.contains('/episode/dub-1/')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: 'file:"https://cdn.qesset.test/dub_ep1.m3u8"',
                ),
              );
            }
            return handler.reject(DioException(requestOptions: options, type: DioExceptionType.badResponse));
          },
        ),
      );

      final resolver = CommunityStreamResolver(dio: dio);
      final stream = await resolver.resolveStream(
        title: 'زهور الدم',
        isTv: true,
        episode: 1,
        isTurkish: true,
      );

      expect(stream, isNotNull);
      expect(stream!.url, 'https://cdn.qesset.test/orig_ep1.m3u8');
      expect(stream.audioType, StreamAudioType.original);
      expect(stream.backupSources.any((b) => b.url == 'https://cdn.qesset.test/dub_ep1.m3u8' && b.audioType == StreamAudioType.dubbed), isTrue);
    });

    test('Qesset returns labeled dubbed last-resort when allowDubbedFallback is true and no original exists', () async {
      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final url = Uri.decodeFull(options.uri.toString());
            if (url.contains('qesset.net/?s=')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '''
                    <html><body>
                      <a href="https://qesset.net/watch/tvshow/kan-cicekleri-mudblij/" title="مسلسل زهور الدم مدبلج">مسلسل زهور الدم مدبلج</a>
                    </body></html>
                  ''',
                ),
              );
            }
            if (url.contains('/watch/tvshow/kan-cicekleri-mudblij')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '<a href="https://qesset.net/episode/dub-4/" title="الحلقة 4 مدبلج">الحلقة 4</a>',
                ),
              );
            }
            if (url.contains('/episode/dub-4/')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: 'file:"https://cdn.qesset.test/dub_ep4.m3u8"',
                ),
              );
            }
            return handler.reject(DioException(requestOptions: options, type: DioExceptionType.badResponse));
          },
        ),
      );

      final resolver = CommunityStreamResolver(dio: dio);
      final stream = await resolver.resolveStream(
        title: 'زهور الدم',
        isTv: true,
        episode: 4,
        isTurkish: true,
        allowDubbedFallback: true,
      );

      expect(stream, isNotNull);
      expect(stream!.url, 'https://cdn.qesset.test/dub_ep4.m3u8');
      expect(stream.audioType, StreamAudioType.dubbed);
      expect(stream.serverName, contains('Dubbed • مدبلج'));
    });

    test('resolveStream prefers Akwam original over Qesset dubbed fallback and attaches dubbed as backup', () async {
      final dio = Dio()..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final url = Uri.decodeFull(options.uri.toString());
            if (url.contains('qesset.net/?s=')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '''
                    <html><body>
                      <a href="https://qesset.net/watch/tvshow/kan-cicekleri-mudblij/" title="مسلسل زهور الدم مدبلج">مسلسل زهور الدم مدبلج</a>
                    </body></html>
                  ''',
                ),
              );
            }
            if (url.contains('/watch/tvshow/kan-cicekleri-mudblij')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '<a href="https://qesset.net/episode/dub-4/" title="الحلقة 4 مدبلج">الحلقة 4</a>',
                ),
              );
            }
            if (url.contains('/episode/dub-4/')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: 'file:"https://cdn.qesset.test/dub_ep4.m3u8"',
                ),
              );
            }
            if (url.contains('akwam.ss/search?q=')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '<a href="https://akwam.ss/series/99/زهور-الدم-مترجم" title="مسلسل زهور الدم مترجم">زهور الدم مترجم</a>',
                ),
              );
            }
            if (url.contains('/series/99/')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '<a href="https://akwam.ss/episode/9904/الحلقة-4">الحلقة 4</a>',
                ),
              );
            }
            if (url.contains('/episode/9904/')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '<a href="https://akwam.ss/watch/777/9904/زهور-الدم">مشاهدة</a>',
                ),
              );
            }
            if (url.contains('/watch/777/')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '<video><source src="https://cdn.akwam.test/orig_ep4.mp4"></video>',
                ),
              );
            }
            return handler.reject(DioException(requestOptions: options, type: DioExceptionType.badResponse));
          },
        ),
      );

      final resolver = CommunityStreamResolver(dio: dio);
      final stream = await resolver.resolveStream(
        title: 'زهور الدم',
        isTv: true,
        episode: 4,
        isTurkish: true,
        allowDubbedFallback: true,
      );

      expect(stream, isNotNull);
      expect(stream!.url, 'https://cdn.akwam.test/orig_ep4.mp4');
      expect(stream.audioType, StreamAudioType.original);
      expect(
        stream.backupSources.any((b) => b.url == 'https://cdn.qesset.test/dub_ep4.m3u8' && b.audioType == StreamAudioType.dubbed),
        isTrue,
      );
    });
  });
}
