import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../../../../core/network/api_client.dart';
import '../../domain/models/stream_source.dart';
import 'cyberlocker_extractors.dart';
import 'media_verifier.dart';
import 'packer_js_unpacker.dart';

/// Direct stream resolver for WeCima / MyCima (ماي سيما / وي سيما).
/// Traverses active mirrors to discover Arabic and Turkish drama streams,
/// extracting cyberlockers (Uqload, Vidmoly, Streamwish, Doodstream) and direct media.
class WecimaResolver {
  final Dio _dio;
  final UniversalCyberlockerResolver _cyberlockerResolver;

  static const List<String> defaultMirrors = [
    'https://weciema.net',
    'https://myweecima.casa',
  ];

  WecimaResolver({
    Dio? dio,
    UniversalCyberlockerResolver? cyberlockerResolver,
  })  : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(milliseconds: 2500),
                receiveTimeout: const Duration(milliseconds: 2500),
                validateStatus: (status) => status != null && status < 500,
                headers: {
                  'User-Agent':
                      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
                  'Accept':
                      'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
                  'Accept-Language': 'ar,en-US;q=0.9,en;q=0.8',
                },
              ),
            ),
        _cyberlockerResolver = cyberlockerResolver ?? UniversalCyberlockerResolver();

  /// Resolves a direct playable stream from WeCima mirrors.
  Future<StreamSource?> resolve({
    required String title,
    String? originalTitle,
    String? arabicTitle,
    bool isTv = false,
    int? season,
    int? episode,
    int? year,
    bool preferSubbed = false,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken != null && cancelToken.isCancelled) return null;

    final cleanTitle = title.trim();
    final cleanArabic = arabicTitle?.trim();
    final searchQuery = (cleanArabic != null && cleanArabic.isNotEmpty) ? cleanArabic : cleanTitle;
    if (searchQuery.isEmpty) return null;

    // Language guard: WeCima is an Arabic-indexed platform.
    // If neither title nor arabicTitle contains Arabic characters, return null immediately (0ms)
    // to preserve 100% of bandwidth and execution speed for Hollywood fast paths.
    final hasArabicScript = RegExp(r'[\u0600-\u06FF]').hasMatch(searchQuery) ||
        RegExp(r'[\u0600-\u06FF]').hasMatch(cleanTitle);
    if (!hasArabicScript) {
      return null;
    }

    debugPrint('[WecimaResolver] Searching WeCima for "$searchQuery" (title: "$cleanTitle", isTv: $isTv, S:$season E:$episode)');

    for (final base in defaultMirrors) {
      if (cancelToken != null && cancelToken.isCancelled) return null;
      try {
        final searchUrls = [
          '$base/search.php?keywords=${Uri.encodeComponent(searchQuery)}',
          '$base/search?s=${Uri.encodeComponent(searchQuery)}',
        ];

        Response? res;
        for (final searchUrl in searchUrls) {
          try {
            final r = await _dio.get(
              searchUrl,
              cancelToken: cancelToken,
              options: Options(headers: {'Referer': '$base/'}),
            );
            if (r.statusCode == 200) {
              res = r;
              break;
            }
          } catch (_) {}
        }

        if (res == null || res.statusCode != 200) continue;
        final html = res.data.toString();

        final aliases = <String>{
          if (cleanTitle.isNotEmpty) cleanTitle,
          if (originalTitle != null && originalTitle.trim().isNotEmpty) originalTitle.trim(),
          if (cleanArabic != null && cleanArabic.isNotEmpty) cleanArabic,
        };
        // 1. Locate matching media card link in search results
        final targetUrl = _findMatchingLink(
          html,
          base,
          title: searchQuery,
          aliases: aliases,
          isTv: isTv,
          season: season,
          episode: episode,
          year: year,
          preferSubbed: preferSubbed,
        );
        if (targetUrl == null) continue;

        debugPrint('[WecimaResolver] Found matched page on $base: $targetUrl');

        // 2. If it's a TV series hub page and we need a specific episode
        String watchPageUrl = targetUrl;
        if (isTv && episode != null && (targetUrl.contains('/series/') || targetUrl.contains('/season/'))) {
          final epPage = await _findEpisodePage(targetUrl, episode, cancelToken: cancelToken);
          if (epPage != null) {
            watchPageUrl = epPage;
          }
        }

        // 3. Inspect watch page or download page for cyberlockers
        final stream = await _extractFromWatchPage(watchPageUrl, cancelToken: cancelToken);
        if (stream != null) {
          debugPrint('[WecimaResolver] Successfully resolved stream from WeCima: ${stream.url}');
          return stream;
        }
      } catch (e) {
        if (e is DioException && e.type == DioExceptionType.cancel) return null;
        debugPrint('[WecimaResolver] Error on mirror $base: $e');
      }
    }

    return null;
  }

  /// Locates the most relevant link for a movie or TV show from WeCima search HTML.
  String? _findMatchingLink(
    String html,
    String base, {
    required String title,
    Set<String>? aliases,
    required bool isTv,
    int? season,
    int? episode,
    int? year,
    bool preferSubbed = false,
  }) {
    final linkRegex = RegExp(r'<a[^>]+href="([^"]+)"([^>]*)>([\s\S]*?)</a>', caseSensitive: false);
    final candidates = <({String url, double score})>[];

    for (final m in linkRegex.allMatches(html)) {
      final href = m.group(1) ?? '';
      final attrs = m.group(2) ?? '';
      final inner = m.group(3) ?? '';
      if (!href.startsWith('http') && !href.startsWith('/')) continue;
      if (href.contains('/category/') || href.contains('#') || href.contains('wp-login')) continue;

      final fullUrl = href.startsWith('http') ? href : '$base$href';

      // Extract title attribute from <a> tag if present
      final titleAttrMatch = RegExp(r'''title=["']([^"']+)["']''', caseSensitive: false).firstMatch(attrs);
      final rawTitle = titleAttrMatch?.group(1) ?? '';

      // Strip HTML tags from inner content
      final innerText = inner.replaceAll(RegExp(r'<[^>]*>'), ' ').trim();
      final uri = Uri.tryParse(fullUrl);
      final slug = (uri != null && uri.pathSegments.isNotEmpty)
          ? uri.pathSegments.last.replaceAll('-', ' ')
          : '';
      final candidateTitle = rawTitle.isNotEmpty ? rawTitle : (slug.isNotEmpty ? slug : innerText);

      final verification = MediaVerifier.verifyCandidate(
        validAliases: aliases ?? {title},
        candidateTitle: candidateTitle,
        fullContext: '$innerText $slug $fullUrl',
        releaseYear: year,
        isTv: isTv,
        episode: episode,
        acceptanceThreshold: 0.50,
        preferSubbed: preferSubbed,
      );
      final score = verification.isAccepted ? verification.score : 0.0;

      if (isTv) {
        if (episode != null && fullUrl.contains('/episode/')) {
          if (score >= 0.5) {
            candidates.add((url: fullUrl, score: score + 1.0));
          }
        } else if (fullUrl.contains('/series/') || fullUrl.contains('/season/')) {
          if (score >= 0.5) {
            candidates.add((url: fullUrl, score: score));
          }
        }
      } else {
        if (fullUrl.contains('watch') || fullUrl.contains('/movie/') || fullUrl.contains('/post/') || fullUrl.contains('video')) {
          if (score >= 0.5) {
            candidates.add((url: fullUrl, score: score));
          }
        }
      }
    }

    if (candidates.isEmpty) return null;

    // Pick candidate with highest matching score
    candidates.sort((a, b) => b.score.compareTo(a.score));
    return candidates.first.url;
  }

  /// Navigates a series hub page to locate a specific episode page.
  Future<String?> _findEpisodePage(String hubUrl, int episodeNum, {CancelToken? cancelToken}) async {
    try {
      final res = await _dio.get(hubUrl, cancelToken: cancelToken);
      if (res.statusCode != 200) return null;
      final html = res.data.toString();

      final epStr = episodeNum.toString();
      final epRegex = RegExp(
        r'''href="([^"]*(?:episode|الحلقة)[^"]*(?<!\d)''' + epStr + r'''(?!\d)[^"]*)"''',
        caseSensitive: false,
      );

      final match = epRegex.firstMatch(html);
      if (match != null) {
        final href = match.group(1)!;
        if (href.startsWith('http')) return href;
        final base = Uri.parse(hubUrl).origin;
        return '$base$href';
      }
    } catch (_) {}
    return null;
  }

  /// Extracts streams from a WeCima episode or movie watch page.
  Future<StreamSource?> _extractFromWatchPage(String pageUrl, {CancelToken? cancelToken}) async {
    try {
      final res = await _dio.get(
        pageUrl,
        cancelToken: cancelToken,
        options: Options(headers: {'Referer': pageUrl}),
      );
      if (res.statusCode != 200) return null;
      final html = res.data.toString();

      // 1. Scan for Universal Cyberlocker embeds (Uqload, Vidmoly, Streamwish, Doodstream)
      final embedRegex = RegExp(
        r'''(?:<iframe[^>]+src|<a[^>]+href|data-url)=["'](https?://[^"']+)["']''',
        caseSensitive: false,
      );

      for (final m in embedRegex.allMatches(html)) {
        if (cancelToken != null && cancelToken.isCancelled) return null;
        final link = m.group(1)!;
        if (_cyberlockerResolver.canHandle(link)) {
          final stream = await _cyberlockerResolver.extract(link, cancelToken: cancelToken);
          if (stream != null) return stream;
        }
      }

      // 2. Direct HTML5 video (.mp4 or .m3u8)
      final directMedia = PackerJsUnpacker.extractMediaUrl(html);
      if (directMedia != null && directMedia.isNotEmpty) {
        return StreamSource(
          url: directMedia,
          serverName: 'WeCima Direct',
          quality: '1080p',
          headers: {'Referer': pageUrl, 'User-Agent': ApiClient.defaultUserAgent},
        );
      }
    } catch (_) {}
    return null;
  }
}
