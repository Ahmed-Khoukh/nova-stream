import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/features/vod/data/sources/open_subtitles_service.dart';
import 'package:nova_iptv/features/vod/data/sources/subdl_service.dart';
import 'package:nova_iptv/features/vod/data/sources/tmdb_service.dart';
import 'package:nova_iptv/features/vod/data/sources/unified_subtitle_service.dart';

void main() {
  group('OpenSubtitlesService', () {
    test('parses and ranks Arabic subtitles prioritizing WEB-DL', () async {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'subtitles': [
                    {
                      'id': '1',
                      'url': 'https://subs.test/eng.srt',
                      'lang': 'eng',
                      'subtitleFileName': 'The.Batman.2022.eng.srt',
                    },
                    {
                      'id': '2',
                      'url': 'https://subs.test/ara_hdrip.srt',
                      'lang': 'ara',
                      'subtitleFileName': 'The.Batman.2022.HDRip.ara.srt',
                    },
                    {
                      'id': '3',
                      'url': 'https://subs.test/ara_webdl.srt',
                      'lang': 'ara',
                      'subtitleFileName': 'The.Batman.2022.WEB-DL.ara.srt',
                    },
                  ],
                },
              ),
            );
          },
        ),
      );

      final service = OpenSubtitlesService(customDio: dio);
      final subs = await service.getArabicSubtitles(imdbId: 'tt1877830');

      expect(subs.length, equals(2));
      expect(subs.every((s) => s.lang == 'ara'), isTrue);
      // WEB-DL ranked before HDRip
      expect(subs.first.url, equals('https://subs.test/ara_webdl.srt'));
    });
  });

  group('SubdlService', () {
    test('returns empty list gracefully when API key is missing', () async {
      final service = SubdlService(apiKey: null);
      final results = await service.getSubtitles(tmdbId: 414906);
      expect(results, isEmpty);
    });

    test('parses SubDL JSON results with full download URL', () async {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'status': true,
                  'results': [
                    {
                      'sd_id': 991,
                      'release_name': 'Squid.Game.S01E01.KOREAN.1080p.WEB-DL',
                      'name': 'Squid Game S01E01',
                      'lang': 'Arabic',
                      'url': '/subtitle/squid-game-s01e01-arabic-991.zip',
                    }
                  ],
                },
              ),
            );
          },
        ),
      );

      final service = SubdlService(apiKey: 'test_key', customDio: dio);
      final subs = await service.getSubtitles(tmdbId: 93405, isTv: true, season: 1, episode: 1);

      expect(subs.length, equals(1));
      expect(subs.first.id, equals('subdl_991'));
      expect(subs.first.url, equals('https://dl.subdl.com/subtitle/squid-game-s01e01-arabic-991.zip'));
      expect(subs.first.fileName, contains('Squid.Game'));
    });
  });

  group('UnifiedSubtitleService', () {
    test('resolves Arabic subtitles through OpenSubtitles when SubDL has no key', () async {
      final openDio = Dio();
      openDio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.path.contains('tt1877830')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'subtitles': [
                      {
                        'id': 'sub_123',
                        'url': 'https://subs5.strem.io/file/123.srt',
                        'lang': 'ara',
                        'subtitleFileName': 'The.Batman.2022.Arabic.srt',
                      }
                    ],
                  },
                ),
              );
            }
            return handler.reject(DioException(requestOptions: options));
          },
        ),
      );

      final tmdbDio = Dio();
      tmdbDio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.path.contains('/movie/414906/external_ids')) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {'imdb_id': 'tt1877830'},
                ),
              );
            }
            return handler.reject(DioException(requestOptions: options));
          },
        ),
      );

      final tmdbService = TmdbService(dio: tmdbDio);
      final openSubService = OpenSubtitlesService(customDio: openDio);
      final subdlService = SubdlService(apiKey: null);

      final unifiedService = UnifiedSubtitleService(
        tmdbService: tmdbService,
        openSubtitlesService: openSubService,
        subdlService: subdlService,
      );

      final subs = await unifiedService.getArabicSubtitles(tmdbId: 414906, isTv: false);

      expect(subs.length, equals(1));
      expect(subs.first.id, equals('sub_123'));
      expect(subs.first.url, equals('https://subs5.strem.io/file/123.srt'));
      expect(subs.first.lang, equals('ara'));

      // In-memory cache should return same list on second call without network hits
      final cachedSubs = await unifiedService.getArabicSubtitles(tmdbId: 414906, isTv: false);
      expect(cachedSubs.length, equals(1));
      expect(identical(cachedSubs, subs), isTrue);
    });

    test('isValidSubtitleBytes accepts Arabic SRT and rejects HTML error pages or ZIP archives', () {
      final validSrt = utf8.encode('1\n00:00:01,000 --> 00:00:03,000\nمرحباً بكم\n');
      final htmlDoc = utf8.encode('<!DOCTYPE html><html><body>Rate limited</body></html>');
      final htmlTag = utf8.encode('  <html><head><title>502</title></head></html>');
      final zipBytes = <int>[0x50, 0x4B, 0x03, 0x04, 0x14, 0x00, 0x00, 0x00, 0x08, 0x00];

      expect(UnifiedSubtitleService.isValidSubtitleBytes(validSrt), isTrue);
      expect(UnifiedSubtitleService.isValidSubtitleBytes(htmlDoc), isFalse);
      expect(UnifiedSubtitleService.isValidSubtitleBytes(htmlTag), isFalse);
      expect(UnifiedSubtitleService.isValidSubtitleBytes(zipBytes), isFalse);
    });

    test('downloadSubtitleToLocal rejects 200 OK HTML error pages without caching them', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final tempDir = Directory.systemTemp.createTempSync('nova_sub_test_');
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => tempDir.path);
      addTearDown(() async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) => handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: utf8.encode('<!DOCTYPE html><html><body>Cloudflare challenge</body></html>'),
              ),
            ),
          ),
        );

      final service = UnifiedSubtitleService(
        tmdbService: TmdbService(dio: dio),
        dio: dio,
      );

      const item = SubtitleItem(
        id: 'bad_html',
        url: 'https://subs.test/bad_html.srt',
        lang: 'ara',
      );
      final path = await service.downloadSubtitleToLocal(item);

      expect(path, isNull);
      expect(File('${tempDir.path}/subtitle_bad_html.srt').existsSync(), isFalse);
    });

    test('evicts oldest memory cache entries past 50 items', () async {
      int fetchCount = 0;
      final openDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              fetchCount++;
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'subtitles': [
                      {
                        'id': 's_$fetchCount',
                        'url': 'https://subs5.strem.io/file/$fetchCount.srt',
                        'lang': 'ara',
                      }
                    ],
                  },
                ),
              );
            },
          ),
        );

      final unifiedService = UnifiedSubtitleService(
        tmdbService: TmdbService(dio: Dio()),
        openSubtitlesService: OpenSubtitlesService(customDio: openDio),
        subdlService: SubdlService(apiKey: null),
      );

      for (var i = 1; i <= 55; i++) {
        await unifiedService.getArabicSubtitles(
          tmdbId: i,
          isTv: false,
          explicitImdbId: 'tt00000$i',
        );
      }
      expect(fetchCount, 55);

      // Item 55 is still cached -> no network hit
      await unifiedService.getArabicSubtitles(
        tmdbId: 55,
        isTv: false,
        explicitImdbId: 'tt0000055',
      );
      expect(fetchCount, 55);

      // Item 1 was evicted -> triggers network hit
      await unifiedService.getArabicSubtitles(
        tmdbId: 1,
        isTv: false,
        explicitImdbId: 'tt000001',
      );
      expect(fetchCount, 56);
    });

    test('downloadSubtitleToLocal hashes long item IDs to stay within 255-byte filenames', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final tempDir = Directory.systemTemp.createTempSync('nova_sub_hash_test_');
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => tempDir.path);
      addTearDown(() async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final dlDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              return handler.resolve(
                Response<List<int>>(
                  requestOptions: options,
                  statusCode: 200,
                  data: utf8.encode('1\n00:00:01,000 --> 00:00:03,000\nمرحبا\n'),
                ),
              );
            },
          ),
        );

      final unifiedService = UnifiedSubtitleService(
        tmdbService: TmdbService(dio: Dio()),
        dio: dlDio,
      );
      final longId = 'https://subs.test/${'a' * 300}.srt';
      final path = await unifiedService.downloadSubtitleToLocal(
        SubtitleItem(
          id: longId,
          url: longId,
          lang: 'ara',
          fileName: 'sub.srt',
        ),
      );

      expect(path, isNotNull);
      expect(path!.startsWith(tempDir.path), isTrue);
      final fileName = path.split(RegExp(r'[/\\]')).last;
      expect(fileName.length, lessThan(64));
      expect(File(path).existsSync(), isTrue);
    });

    test('downloadSubtitleToLocal prunes subtitle temp files older than 7 days while keeping fresh ones', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final tempDir = Directory.systemTemp.createTempSync('nova_sub_prune_test_');
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => tempDir.path);
      addTearDown(() async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final staleFile = File('${tempDir.path}/subtitle_stale_old.srt')
        ..writeAsStringSync('1\n00:00:01,000 --> 00:00:02,000\nold\n');
      staleFile.setLastModifiedSync(DateTime.now().subtract(const Duration(days: 10)));

      final freshFile = File('${tempDir.path}/subtitle_fresh_keep.srt')
        ..writeAsStringSync('1\n00:00:01,000 --> 00:00:02,000\nfresh\n');

      final dlDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) => handler.resolve(
              Response<List<int>>(
                requestOptions: options,
                statusCode: 200,
                data: utf8.encode('1\n00:00:01,000 --> 00:00:03,000\nمرحبا\n'),
              ),
            ),
          ),
        );

      final unifiedService = UnifiedSubtitleService(
        tmdbService: TmdbService(dio: Dio()),
        dio: dlDio,
      );
      final downloadedPath = await unifiedService.downloadSubtitleToLocal(
        const SubtitleItem(
          id: 'new_sub_item',
          url: 'https://subs.test/new.srt',
          lang: 'ara',
        ),
      );

      expect(downloadedPath, isNotNull);
      expect(staleFile.existsSync(), isFalse);
      expect(freshFile.existsSync(), isTrue);
      expect(File(downloadedPath!).existsSync(), isTrue);
    });
  });
}
