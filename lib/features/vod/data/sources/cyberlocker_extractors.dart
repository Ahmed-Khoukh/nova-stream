import 'dart:math';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../../../../core/network/api_client.dart';
import '../../../player/logic/player_stream_helpers.dart';
import '../../domain/models/stream_provider.dart';
import '../../domain/models/stream_source.dart';
import 'community_stream_resolver.dart';
import 'packer_js_unpacker.dart';

/// Pure Dart extractor for Uqload video hosting (used extensively by Egyptian & Arabic platforms).
class UqloadExtractor {
  final Dio _dio;

  UqloadExtractor({Dio? customDio})
      : _dio = customDio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 4),
                receiveTimeout: const Duration(seconds: 4),
                headers: {
                  'User-Agent': ApiClient.defaultUserAgent,
                },
              ),
            );

  Future<StreamSource?> extract(String embedUrl, {CancelToken? cancelToken}) async {
    try {
      final response = await _dio.get(
        embedUrl,
        cancelToken: cancelToken,
        options: Options(
          headers: {
            'User-Agent': ApiClient.defaultUserAgent,
            'Referer': embedUrl,
          },
        ),
      );
      final html = response.data.toString();

      // 1. Check sources: ["https://.../v.mp4"]
      final sourcesRegex = RegExp(r'''sources:\s*\[\s*["']([^"']+\.mp4[^"']*)["']''');
      var match = sourcesRegex.firstMatch(html);

      // 2. Check source: "https://.../v.mp4" or src: "..."
      match ??= RegExp(r'''(?:source|src):\s*["'](https?://[^"']+\.mp4[^"']*)["']''').firstMatch(html);

      // 3. Check HTML5 <source src="...mp4">
      match ??= RegExp(r'''<source[^>]+src=["'](https?://[^"']+\.mp4[^"']*)["']''').firstMatch(html);

      if (match != null) {
        final videoUrl = match.group(1)!;
        return StreamSource(
          url: videoUrl,
          serverName: 'Uqload HighSpeed (MP4)',
          quality: '1080p',
          headers: {
            'User-Agent': ApiClient.defaultUserAgent,
            'Referer': embedUrl,
          },
        );
      }
    } catch (e) {
      if (e is DioException && e.type == DioExceptionType.cancel) return null;
      debugPrint('UqloadExtractor failed for $embedUrl: $e');
    }
    return null;
  }
}

/// Pure Dart extractor for Vidmoly video hosting (used extensively by Turkish & Arab drama).
class VidmolyExtractor {
  final Dio _dio;

  VidmolyExtractor({Dio? customDio})
      : _dio = customDio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 4),
                receiveTimeout: const Duration(seconds: 4),
                headers: {
                  'User-Agent': ApiClient.defaultUserAgent,
                },
              ),
            );

  Future<StreamSource?> extract(String embedUrl, {CancelToken? cancelToken}) async {
    try {
      final response = await _dio.get(
        embedUrl,
        cancelToken: cancelToken,
        options: Options(
          headers: {
            'User-Agent': ApiClient.defaultUserAgent,
            'Referer': embedUrl,
          },
        ),
      );
      final html = response.data.toString();

      // 1. Direct inline file or sources definition
      final directMatch = RegExp(r'''(?:file|src):\s*["'](https?://[^"']+\.m3u8[^"']*)["']''').firstMatch(html);
      if (directMatch != null) {
        return StreamSource(
          url: directMatch.group(1)!,
          serverName: 'Vidmoly HighSpeed (HLS)',
          quality: '1080p',
          headers: {
            'User-Agent': ApiClient.defaultUserAgent,
            'Referer': embedUrl,
          },
        );
      }

      // 2. Packed JS unpacker
      final mediaUrl = PackerJsUnpacker.extractMediaUrl(html);
      if (mediaUrl != null && mediaUrl.isNotEmpty) {
        return StreamSource(
          url: mediaUrl,
          serverName: 'Vidmoly HighSpeed (HLS)',
          quality: '1080p',
          headers: {
            'User-Agent': ApiClient.defaultUserAgent,
            'Referer': embedUrl,
          },
        );
      }
    } catch (e) {
      if (e is DioException && e.type == DioExceptionType.cancel) return null;
      debugPrint('VidmolyExtractor failed for $embedUrl: $e');
    }
    return null;
  }
}

/// Pure Dart extractor for Streamwish / Filelions / Awish cyberlockers.
class StreamwishExtractor {
  final Dio _dio;

  StreamwishExtractor({Dio? customDio})
      : _dio = customDio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 4),
                receiveTimeout: const Duration(seconds: 4),
                headers: {
                  'User-Agent': ApiClient.defaultUserAgent,
                },
              ),
            );

  Future<StreamSource?> extract(String embedUrl, {CancelToken? cancelToken}) async {
    try {
      final response = await _dio.get(
        embedUrl,
        cancelToken: cancelToken,
        options: Options(
          headers: {
            'User-Agent': ApiClient.defaultUserAgent,
            'Referer': embedUrl,
          },
        ),
      );
      final html = response.data.toString();

      // 1. Packed JS unpacker (standard on Streamwish)
      final mediaUrl = PackerJsUnpacker.extractMediaUrl(html);
      if (mediaUrl != null && mediaUrl.isNotEmpty) {
        return StreamSource(
          url: mediaUrl,
          serverName: 'Streamwish HighSpeed (HLS)',
          quality: '1080p',
          headers: {
            'User-Agent': ApiClient.defaultUserAgent,
            'Referer': embedUrl,
          },
        );
      }

      // 2. Direct inline file
      final directMatch = RegExp(r'''(?:file|src):\s*["'](https?://[^"']+\.m3u8[^"']*)["']''').firstMatch(html);
      if (directMatch != null) {
        return StreamSource(
          url: directMatch.group(1)!,
          serverName: 'Streamwish HighSpeed (HLS)',
          quality: '1080p',
          headers: {
            'User-Agent': ApiClient.defaultUserAgent,
            'Referer': embedUrl,
          },
        );
      }
    } catch (e) {
      if (e is DioException && e.type == DioExceptionType.cancel) return null;
      debugPrint('StreamwishExtractor failed for $embedUrl: $e');
    }
    return null;
  }
}

/// Pure Dart extractor for Doodstream cyberlockers (dood.to, doodstream, ds2play).
class DoodstreamExtractor {
  final Dio _dio;

  DoodstreamExtractor({Dio? customDio})
      : _dio = customDio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 4),
                receiveTimeout: const Duration(seconds: 4),
                headers: {
                  'User-Agent': ApiClient.defaultUserAgent,
                },
              ),
            );

  Future<StreamSource?> extract(String embedUrl, {CancelToken? cancelToken}) async {
    try {
      final response = await _dio.get(
        embedUrl,
        cancelToken: cancelToken,
        options: Options(
          headers: {
            'User-Agent': ApiClient.defaultUserAgent,
            'Referer': embedUrl,
          },
        ),
      );
      final html = response.data.toString();

      // Match pass_md5 token path
      final passMatch = RegExp(r'''/pass_md5/[^"'\s]+''').firstMatch(html);
      if (passMatch != null) {
        final passPath = passMatch.group(0)!;
        final origin = Uri.parse(embedUrl).origin;
        final passRes = await _dio.get(
          '$origin$passPath',
          cancelToken: cancelToken,
          options: Options(
            headers: {
              'User-Agent': ApiClient.defaultUserAgent,
              'Referer': embedUrl,
            },
          ),
        );
        final passToken = passRes.data.toString().trim();
        if (passToken.isNotEmpty && passToken.startsWith('http')) {
          final tokenMatch = RegExp(r'/pass_md5/([a-zA-Z0-9_-]+)').firstMatch(passPath);
          final token = tokenMatch?.group(1) ?? 'nova';
          const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
          final rand = Random();
          final randomSuffix = List.generate(10, (_) => chars[rand.nextInt(chars.length)]).join();
          final separator = passToken.endsWith('/') || passToken.endsWith('~') ? '' : '~';
          final streamUrl = '$passToken$separator$randomSuffix?token=$token&expiry=${DateTime.now().millisecondsSinceEpoch}';
          return StreamSource(
            url: streamUrl,
            serverName: 'Doodstream HighSpeed (MP4)',
            quality: '1080p',
            headers: {
              'User-Agent': ApiClient.defaultUserAgent,
              'Referer': embedUrl,
            },
          );
        }
      }

      // Fallback: direct mp4 match
      final directMatch = RegExp(r'''(https?://[^"'\s]+\.mp4[^"'\s]*)''').firstMatch(html);
      if (directMatch != null) {
        return StreamSource(
          url: directMatch.group(1)!,
          serverName: 'Doodstream HighSpeed (MP4)',
          quality: '1080p',
          headers: {
            'User-Agent': ApiClient.defaultUserAgent,
            'Referer': embedUrl,
          },
        );
      }
    } catch (e) {
      if (e is DioException && e.type == DioExceptionType.cancel) return null;
      debugPrint('DoodstreamExtractor failed for $embedUrl: $e');
    }
    return null;
  }
}

/// Pure Dart extractor for Miravd / Miravid cyberlockers (primary hoster for Turkish drama on Esheqq).
class MiravdExtractor {
  final Dio _dio;

  MiravdExtractor({Dio? customDio})
      : _dio = customDio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 4),
                receiveTimeout: const Duration(seconds: 4),
                headers: {
                  'User-Agent': ApiClient.defaultUserAgent,
                },
              ),
            );

  Future<StreamSource?> extract(String embedUrl, {CancelToken? cancelToken}) async {
    try {
      final response = await _dio.get(
        embedUrl,
        cancelToken: cancelToken,
        options: Options(
          headers: {
            'User-Agent': ApiClient.defaultUserAgent,
            'Referer': 'https://ww.esheqq.xyz/',
          },
        ),
      );
      final html = response.data.toString();

      // Miravd uses Dean Edwards JavaScript Packer or direct file string
      final extractedUrl = PackerJsUnpacker.extractMediaUrl(html);
      if (extractedUrl != null && extractedUrl.startsWith('http')) {
        final headers = buildPlaybackHeaders(null, extractedUrl);
        if (!headers.containsKey('Referer')) {
          final origin = Uri.tryParse(embedUrl)?.origin ?? 'https://miravd.com';
          headers['Referer'] = '$origin/';
          headers['Origin'] = origin;
        }

        return CommunityStreamResolver.unwrapUrlsetWithDio(
          _dio,
          StreamSource(
            url: extractedUrl,
            serverName: 'Miravd FastHLS (1080p)',
            quality: '1080p',
            headers: headers,
          ),
          cancelToken: cancelToken,
        );
      }
    } catch (e) {
      if (e is DioException && e.type == DioExceptionType.cancel) return null;
      debugPrint('MiravdExtractor failed for $embedUrl: $e');
    }
    return null;
  }
}

/// Universal Cyberlocker Resolver that routes any embed to its specialized extractor.
class UniversalCyberlockerResolver {
  final UqloadExtractor uqloadExtractor;
  final VidmolyExtractor vidmolyExtractor;
  final StreamwishExtractor streamwishExtractor;
  final DoodstreamExtractor doodstreamExtractor;
  final MiravdExtractor miravdExtractor;

  UniversalCyberlockerResolver({
    UqloadExtractor? customUqload,
    VidmolyExtractor? customVidmoly,
    StreamwishExtractor? customStreamwish,
    DoodstreamExtractor? customDoodstream,
    MiravdExtractor? customMiravd,
  })  : uqloadExtractor = customUqload ?? UqloadExtractor(),
        vidmolyExtractor = customVidmoly ?? VidmolyExtractor(),
        streamwishExtractor = customStreamwish ?? StreamwishExtractor(),
        doodstreamExtractor = customDoodstream ?? DoodstreamExtractor(),
        miravdExtractor = customMiravd ?? MiravdExtractor();

  bool canHandle(String embedUrl) {
    final lower = embedUrl.toLowerCase();
    return lower.contains('uqload') ||
        lower.contains('vidmoly') ||
        lower.contains('streamwish') ||
        lower.contains('embedwish') ||
        lower.contains('wishfast') ||
        lower.contains('filelions') ||
        lower.contains('flions') ||
        lower.contains('dood') ||
        lower.contains('ds2play') ||
        lower.contains('miravd') ||
        lower.contains('miravid') ||
        lower.contains('mwdy');
  }

  Future<StreamSource?> extract(String embedUrl, {CancelToken? cancelToken}) async {
    final lower = embedUrl.toLowerCase();

    if (lower.contains('uqload')) {
      return await uqloadExtractor.extract(embedUrl, cancelToken: cancelToken);
    }
    if (lower.contains('vidmoly')) {
      return await vidmolyExtractor.extract(embedUrl, cancelToken: cancelToken);
    }
    if (lower.contains('streamwish') ||
        lower.contains('embedwish') ||
        lower.contains('wishfast') ||
        lower.contains('filelions') ||
        lower.contains('flions')) {
      return await streamwishExtractor.extract(embedUrl, cancelToken: cancelToken);
    }
    if (lower.contains('dood') || lower.contains('ds2play')) {
      return await doodstreamExtractor.extract(embedUrl, cancelToken: cancelToken);
    }
    if (lower.contains('miravd') || lower.contains('miravid') || lower.contains('mwdy')) {
      return await miravdExtractor.extract(embedUrl, cancelToken: cancelToken);
    }

    return null;
  }
}

/// StreamProvider aggregating Turkish and Arabic cyberlocker streams.
class TurkishArabDramaResolver implements StreamProvider {
  final CommunityStreamResolver? communityResolver;

  @override
  String get id => 'turkish_arab_drama';

  @override
  String get name => 'Turkish & Arab Drama Cloud';

  @override
  int get priority => 2;

  TurkishArabDramaResolver({this.communityResolver});

  @override
  Future<StreamSource?> resolve({
    required int tmdbId,
    required String title,
    required bool isTv,
    int? season,
    int? episode,
    int? year,
    int? expectedRuntimeMinutes,
    bool isShortFilm = false,
    String? originalLanguage,
    CancelToken? cancelToken,
  }) async {
    // Only resolve for Arabic or Turkish drama to avoid blocking Western streams
    final lang = originalLanguage?.toLowerCase().trim();
    if (lang != null && lang.isNotEmpty && lang != 'tr' && lang != 'ar') {
      return null;
    }

    final hasArabicScript = RegExp(r'[\u0600-\u06FF]').hasMatch(title);
    final lowerTitle = title.toLowerCase();
    final hasTurkishChars = lowerTitle.contains('ğ') ||
        lowerTitle.contains('ş') ||
        lowerTitle.contains('ı') ||
        lowerTitle.contains('cicekleri') ||
        lowerTitle.contains('osman');
    final isTurkishLang = lang == 'tr';
    if (!hasArabicScript && !hasTurkishChars && !isTurkishLang && lang != 'ar') {
      return null;
    }

    final resolver = communityResolver;
    if (resolver == null) return null;

    return resolver.resolveStream(
      title: title,
      isTv: isTv,
      season: season,
      episode: episode,
      year: year,
      originalLanguage: originalLanguage,
      isTurkish: isTurkishLang || hasTurkishChars,
      cancelToken: cancelToken,
    );
  }
}
