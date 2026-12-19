import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/utils/arabic_text_matcher.dart';
import '../../../player/logic/player_stream_helpers.dart';
import '../../domain/models/stream_source.dart';
import 'cyberlocker_extractors.dart';
import 'packer_js_unpacker.dart';
import 'wecima_resolver.dart';

/// Community-driven direct stream resolver for Turkish series, Arabic drama,
/// and movies. Extracts direct .m3u8 / .mp4 streams from open media servers
/// (Vidmoly, Streamwish, Akwam, Qesset, Uqload, WeCima) to play in the native libmpv player.
class CommunityStreamResolver {
  final Dio _dio;
  final UniversalCyberlockerResolver _cyberlockerResolver;
  final WecimaResolver _wecimaResolver;



  factory CommunityStreamResolver({
    Dio? dio,
    UniversalCyberlockerResolver? customCyberlockerResolver,
    WecimaResolver? customWecimaResolver,
  }) {
    final effectiveDio = dio ??
        Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 2),
            receiveTimeout: const Duration(seconds: 3),
            validateStatus: (status) => true,
            headers: {
              'User-Agent':
                  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
              'Accept-Language': 'ar,en-US;q=0.9,en;q=0.8',
            },
          ),
        );
    final effectiveCyberlocker = customCyberlockerResolver ??
        UniversalCyberlockerResolver(
          customUqload: UqloadExtractor(customDio: effectiveDio),
          customVidmoly: VidmolyExtractor(customDio: effectiveDio),
          customStreamwish: StreamwishExtractor(customDio: effectiveDio),
          customDoodstream: DoodstreamExtractor(customDio: effectiveDio),
          customMiravd: MiravdExtractor(customDio: effectiveDio),
        );
    final effectiveWecima = customWecimaResolver ??
        WecimaResolver(
          dio: effectiveDio,
          cyberlockerResolver: effectiveCyberlocker,
        );
    return CommunityStreamResolver._(
      effectiveDio,
      effectiveCyberlocker,
      effectiveWecima,
    );
  }

  CommunityStreamResolver._(
    this._dio,
    this._cyberlockerResolver,
    this._wecimaResolver,
  );

  /// Unwraps Nginx `.urlset/master.m3u8` multi-bitrate comma URLs into direct child playlists.
  static Future<StreamSource> unwrapUrlsetWithDio(
    Dio dio,
    StreamSource source, {
    CancelToken? cancelToken,
  }) async {
    final url = source.url;
    if (!url.contains('.urlset') && !url.contains(',')) {
      return source;
    }

    final headers = buildPlaybackHeaders(source.headers, url);
    if (!headers.containsKey('Referer')) {
      final origin = Uri.tryParse(url)?.origin ?? 'https://miravd.com';
      headers['Referer'] = '$origin/';
      headers['Origin'] = origin;
    }

    try {
      final res = await dio.get(
        url,
        cancelToken: cancelToken,
        options: Options(headers: headers),
      );
      final body = res.data.toString();
      final lines = body.split('\n');
      final variants = <({String url, int bandwidth})>[];
      int currentBandwidth = 0;

      for (final line in lines) {
        final trimmed = line.trim();
        if (trimmed.startsWith('#EXT-X-STREAM-INF:')) {
          final bwMatch = RegExp(r'BANDWIDTH=(\d+)').firstMatch(trimmed);
          currentBandwidth = bwMatch != null ? int.tryParse(bwMatch.group(1)!) ?? 0 : 0;
        } else if (trimmed.isNotEmpty && !trimmed.startsWith('#') && trimmed.contains('.m3u8')) {
          final resolved = trimmed.startsWith('http')
              ? trimmed
              : Uri.parse(url).resolve(trimmed).toString();
          variants.add((url: resolved, bandwidth: currentBandwidth));
          currentBandwidth = 0;
        }
      }

      if (variants.isNotEmpty) {
        variants.sort((a, b) => b.bandwidth.compareTo(a.bandwidth));
        final primaryUrl = variants.first.url;
        debugPrint('[CommunityResolver] Unwrapped .urlset master into direct child playlist: $primaryUrl');
        final backupSources = List<StreamSource>.from(source.backupSources);
        for (final v in variants.skip(1)) {
          backupSources.add(
            StreamSource(
              url: v.url,
              serverName: '${source.serverName} (${v.bandwidth > 1000000 ? "720p" : "SD"})',
              quality: v.bandwidth > 1000000 ? '720p' : '480p',
              headers: headers,
            ),
          );
        }
        return source.copyWith(
          url: primaryUrl,
          headers: headers,
          backupSources: backupSources,
        );
      }
    } catch (e) {
      debugPrint('[CommunityResolver] Failed unwrapping .urlset master playlist via HTTP: $e');
    }

    // Defensive fallback: synthesize comma-free child playlist directly to avoid FFmpeg/libmpv comma crashes
    final synthesized = sanitizeStreamUrl(url);
    return source.copyWith(
      url: synthesized,
      headers: headers,
    );
  }

  Future<StreamSource> unwrapUrlset(StreamSource source, {CancelToken? cancelToken}) {
    return unwrapUrlsetWithDio(_dio, source, cancelToken: cancelToken);
  }

  /// Resolves a direct, playable StreamSource for a movie or TV show episode.
  Future<StreamSource?> resolveStream({
    required String title,
    String? originalTitle,
    String? arabicTitle,
    bool isTv = false,
    int? season,
    int? episode,
    int? year,
    String? originalLanguage,
    bool? isTurkish,
    bool allowDubbedFallback = false,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken != null && cancelToken.isCancelled) return null;

    final cleanTitle = title.trim();
    final cleanOrigTitle = originalTitle?.trim();
    final resolvedArabic = (arabicTitle != null && arabicTitle.trim().isNotEmpty)
        ? arabicTitle.trim()
        : (RegExp(r'[\u0600-\u06FF]').hasMatch(cleanTitle) ? cleanTitle : null) ??
            (cleanOrigTitle != null && RegExp(r'[\u0600-\u06FF]').hasMatch(cleanOrigTitle) ? cleanOrigTitle : null);

    debugPrint('[CommunityResolver] Resolving: "$cleanTitle" (arabic: "$resolvedArabic", orig: "$cleanOrigTitle", year: $year) S:$season E:$episode (isTurkish: $isTurkish, lang: $originalLanguage)');

    final isTurkishContent = isTurkish == true ||
        originalLanguage?.toLowerCase() == 'tr';
    final isKoreanOrAnime = originalLanguage?.toLowerCase() == 'ko' ||
        originalLanguage?.toLowerCase() == 'ja';
    final preferSubbed = isTurkishContent || isKoreanOrAnime;

    StreamSource? dubbedFallback;

    Future<StreamSource> withDubbedBackup(StreamSource source) async {
      final unwrapped = await unwrapUrlset(source, cancelToken: cancelToken);
      if (dubbedFallback == null || unwrapped.audioType == StreamAudioType.dubbed) {
        return unwrapped;
      }
      return unwrapped.copyWith(
        backupSources: [...unwrapped.backupSources, dubbedFallback],
      );
    }

    // 1. For TV Series (specifically Turkish Drama): Try Qesset (قصة عشق)
    if (isTv && episode != null && isTurkishContent) {
      debugPrint('[CommunityResolver] Searching Turkish Drama sources (Qesset) for "$resolvedArabic" / "$cleanOrigTitle" Episode $episode');
      final qessetStream = await _resolveFromQesset(
        resolvedArabic ?? cleanTitle,
        cleanOrigTitle ?? cleanTitle,
        episode,
        year: year,
        preferSubbed: true,
        allowDubbedFallback: allowDubbedFallback,
        cancelToken: cancelToken,
      );
      if (qessetStream != null) {
        final unwrapped = await unwrapUrlset(qessetStream, cancelToken: cancelToken);
        if (unwrapped.audioType == StreamAudioType.dubbed) {
          dubbedFallback = unwrapped;
        } else {
          debugPrint('[CommunityResolver] Found Qesset stream: ${unwrapped.url}');
          return unwrapped;
        }
      }
    }

    if (cancelToken != null && cancelToken.isCancelled) return null;

    // 2. Race Akwam, ArabSeed, and WeCima in parallel, returning on the first valid winner
    final akwamQuery = resolvedArabic ?? cleanTitle;
    debugPrint('[CommunityResolver] Racing Akwam + ArabSeed + WeCima in parallel for "$akwamQuery" (preferSubbed: $preferSubbed)');
    final innerCancelToken = CancelToken();
    final raceCompleter = Completer<StreamSource?>();
    cancelToken?.whenCancel.then((_) {
      if (!innerCancelToken.isCancelled) innerCancelToken.cancel('caller_cancelled');
      if (!raceCompleter.isCompleted) raceCompleter.complete(null);
    });
    final racers = <Future<StreamSource?>>[
      _resolveFromAkwam(
        akwamQuery,
        cleanOrigTitle ?? cleanTitle,
        isTv,
        season,
        episode,
        year: year,
        preferSubbed: preferSubbed,
        cancelToken: innerCancelToken,
      ).catchError((_) => null),
      _resolveFromArabseed(
        akwamQuery,
        cleanTitle,
        isTv,
        season,
        episode,
        year: year,
        preferSubbed: preferSubbed,
        cancelToken: innerCancelToken,
      ).catchError((_) => null),
      _wecimaResolver
          .resolve(
            title: akwamQuery,
            isTv: isTv,
            season: season,
            episode: episode,
            year: year,
            preferSubbed: preferSubbed,
            cancelToken: innerCancelToken,
          )
          .timeout(const Duration(seconds: 3), onTimeout: () => null)
          .catchError((_) => null),
    ];

    var remaining = racers.length;
    for (final f in racers) {
      f.then((src) {
        if (src != null && !raceCompleter.isCompleted) {
          if (!innerCancelToken.isCancelled) innerCancelToken.cancel('winner_found');
          raceCompleter.complete(src);
        } else {
          remaining--;
          if (remaining == 0 && !raceCompleter.isCompleted) {
            raceCompleter.complete(null);
          }
        }
      });
    }

    final winningStream = await raceCompleter.future;
    if (winningStream != null) {
      final unwrapped = await withDubbedBackup(winningStream);
      debugPrint('[CommunityResolver] Found parallel community stream (${unwrapped.serverName}): ${unwrapped.url}');
      return unwrapped;
    }

    if (dubbedFallback != null) {
      debugPrint('[CommunityResolver] Returning Qesset labeled dubbed last-resort: ${dubbedFallback.url}');
      return dubbedFallback;
    }

    debugPrint('[CommunityResolver] No direct stream found across all community mirrors');
    return null;
  }

  /// Extracts streams from Qesset (قصة عشق) - Primary source for Turkish series
  Future<StreamSource?> _resolveFromQesset(
    String arabicTitle,
    String originalTitle,
    int episodeNum, {
    int? year,
    bool preferSubbed = true,
    bool allowDubbedFallback = false,
    CancelToken? cancelToken,
  }) async {
    const mirrors = [
      'https://ww.esheqq.xyz',
      'https://qesset.net',
      'https://qeseh.net',
      'https://ww.esheqq.com',
      'https://esheeq.org',
    ];

    final queries = {arabicTitle, originalTitle}.where((q) => q.trim().isNotEmpty).toSet();
    final epStr = episodeNum.toString();
    final linkRegex = RegExp(
      r'href="([^"]*(?:clarus|episode|bolum)[^"]*)"[^>]*title="[^"]*(?<!\d)' + epStr + r'(?!\d)[^"]*"',
    );
    final fallbackLinkRegex = RegExp(
      r'href="([^"]*(?:episode|الحلقة|bolum)[^"]*(?:/|-|_)(?<!\d)' + epStr + r'(?!\d)/?)"',
    );

    Future<StreamSource?> extractEpisodeFromHub(String showUrl, String base) async {
      try {
        final showRes = await _dio.get(
          showUrl,
          cancelToken: cancelToken,
          options: Options(
            followRedirects: true,
            headers: {'User-Agent': ApiClient.defaultUserAgent},
          ),
        );
        if (showRes.statusCode == 200) {
          final showHtml = showRes.data.toString();
          final match = linkRegex.firstMatch(showHtml) ?? fallbackLinkRegex.firstMatch(showHtml);
          if (match != null) {
            final epPageUrl = match.group(1)!;
            final fullEpUrl = epPageUrl.startsWith('http') ? epPageUrl : Uri.parse(base).resolve(epPageUrl).toString();
            debugPrint('[CommunityResolver] Qesset matched episode page: $fullEpUrl');
            return await _extractFromPage(fullEpUrl, cancelToken: cancelToken);
          }
        }
      } catch (_) {}
      return null;
    }

    ({String url, String base, double score})? bestDubbedHub;

    for (final base in mirrors) {
      if (cancelToken != null && cancelToken.isCancelled) return null;
      bool foundMirrorWithMatch = false;
      for (final q in queries) {
        if (cancelToken != null && cancelToken.isCancelled) return null;
        try {
          final query = Uri.encodeComponent(q);
          final searchUrl = '$base/?s=$query';
          debugPrint('[CommunityResolver] Querying Qesset: $searchUrl');

          final res = await _dio.get(
            searchUrl,
            cancelToken: cancelToken,
            options: Options(
              followRedirects: true,
              maxRedirects: 4,
              headers: {'User-Agent': ApiClient.defaultUserAgent},
            ),
          );

          debugPrint('[CommunityResolver] Qesset $base status: ${res.statusCode}');
          if (res.statusCode == 404 || res.statusCode == 403) {
          break;
        }
        if (res.statusCode == 200) {
            var html = res.data.toString();

            // 1. Discover all candidate show hubs and rank using ArabicTextMatcher.
            // Keep dubbed matches separate so Original (مترجم) is strictly preferred while
            // still exposing Dubbed (مدبلج) as a switchable alternate in the native player.
            final hubRegex = RegExp(
              r'''<a[^>]+href="([^"]*(?:yeni-show|tvshow|series|watch/tvshow)/[^"]+)"([^>]*)>([\s\S]*?)</a>''',
              caseSensitive: false,
            );
            final candidates = <({String url, String title, double score})>[];
            final dubbedCandidates = <({String url, String title, double score})>[];

            for (final m in hubRegex.allMatches(html)) {
              final rawHref = m.group(1)!;
              final attrs = m.group(2) ?? '';
              final inner = m.group(3) ?? '';
              final fullUrl = rawHref.startsWith('http') ? rawHref : Uri.parse(base).resolve(rawHref).toString();
              final titleAttr = RegExp(r'''title=["']([^"']+)["']''', caseSensitive: false).firstMatch(attrs)?.group(1) ?? '';
              final innerText = inner.replaceAll(RegExp(r'<[^>]*>'), ' ').trim();
              final slug = Uri.tryParse(fullUrl)?.pathSegments.where((s) => s.isNotEmpty).lastOrNull ?? '';
              final cleanSlug = slug.replaceAll(RegExp(r'[-_]'), ' ');
              final candidateTitle = [titleAttr, cleanSlug, innerText].where((s) => s.isNotEmpty).join(' ');
              final cardContext = '$titleAttr $cleanSlug $innerText $fullUrl';

              final isDubbedHub = ArabicTextMatcher.containsDubbedMarker(cardContext);
              if (preferSubbed && isDubbedHub) {
                final dubScore = ArabicTextMatcher.scoreCandidate(
                  query: q,
                  candidateTitle: candidateTitle,
                  fullContext: cardContext,
                  releaseYear: year,
                  isTv: true,
                  preferSubbed: false,
                );
                if (dubScore >= 0.3) {
                  dubbedCandidates.add((url: fullUrl, title: candidateTitle, score: dubScore));
                }
                continue;
              }

              final score = ArabicTextMatcher.scoreCandidate(
                query: q,
                candidateTitle: candidateTitle,
                fullContext: cardContext,
                releaseYear: year,
                isTv: true,
                preferSubbed: preferSubbed,
              );
              if (score >= 0.3) {
                candidates.add((url: fullUrl, title: candidateTitle, score: score));
              }
            }

            candidates.sort((a, b) => b.score.compareTo(a.score));
            dubbedCandidates.sort((a, b) => b.score.compareTo(a.score));

            if (dubbedCandidates.isNotEmpty &&
                dubbedCandidates.first.score > (bestDubbedHub?.score ?? 0)) {
              bestDubbedHub = (
                url: dubbedCandidates.first.url,
                base: base,
                score: dubbedCandidates.first.score,
              );
            }

            // Visit top non-dubbed show hubs (never blindly fall back to a dubbed hub when preferSubbed is true)
            final hubUrlsToVisit = candidates.take(2).map((c) => c.url).toList();

            Future<StreamSource> attachDubbedAlternate(StreamSource originalSource) async {
              final taggedOriginal = originalSource.copyWith(
                audioType: StreamAudioType.original,
                serverName: '${originalSource.serverName} (Original • مترجم)',
              );
              if (!preferSubbed || dubbedCandidates.isEmpty) return taggedOriginal;

              final rawDub = await extractEpisodeFromHub(dubbedCandidates.first.url, base)
                  .timeout(const Duration(seconds: 4), onTimeout: () => null);
              if (rawDub == null) return taggedOriginal;

              final unwrappedDub = await unwrapUrlset(rawDub, cancelToken: cancelToken);
              final taggedDub = unwrappedDub.copyWith(
                audioType: StreamAudioType.dubbed,
                serverName: '${unwrappedDub.serverName} (Dubbed • مدبلج)',
              );
              return taggedOriginal.copyWith(
                backupSources: [...taggedOriginal.backupSources, taggedDub],
              );
            }

            for (final showUrl in hubUrlsToVisit) {
              debugPrint('[CommunityResolver] Qesset visiting matched show hub: $showUrl');
              final stream = await extractEpisodeFromHub(showUrl, base);
              if (stream != null) {
                return await attachDubbedAlternate(stream);
              }
            }

            // 2. Check directly on the search page for non-dubbed episode links
            final directMatches = [...linkRegex.allMatches(html), ...fallbackLinkRegex.allMatches(html)];
            for (final match in directMatches) {
              final snippet = match.group(0)!;
              final epPageUrl = match.group(1)!;
              if (preferSubbed && ArabicTextMatcher.containsDubbedMarker('$snippet $epPageUrl')) {
                continue;
              }
              final fullEpUrl = epPageUrl.startsWith('http') ? epPageUrl : Uri.parse(base).resolve(epPageUrl).toString();
              debugPrint('[CommunityResolver] Qesset matched direct episode page: $fullEpUrl');
              final stream = await _extractFromPage(fullEpUrl, cancelToken: cancelToken);
              if (stream != null) {
                return await attachDubbedAlternate(stream);
              }
            }
            if (dubbedCandidates.isNotEmpty) {
              foundMirrorWithMatch = true;
              break;
            }
          }
        } catch (e) {
          if (e is DioException && e.type == DioExceptionType.cancel) return null;
          debugPrint('[CommunityResolver] Qesset mirror $base error for "$q": $e');
        }
      }
      if (foundMirrorWithMatch) break;
    }

    if (allowDubbedFallback &&
        bestDubbedHub != null &&
        (cancelToken == null || !cancelToken.isCancelled)) {
      debugPrint('[CommunityResolver] Qesset trying labeled dubbed fallback: ${bestDubbedHub.url}');
      final rawDub = await extractEpisodeFromHub(bestDubbedHub.url, bestDubbedHub.base)
          .timeout(const Duration(seconds: 5), onTimeout: () => null);
      if (rawDub != null) {
        return rawDub.copyWith(
          audioType: StreamAudioType.dubbed,
          serverName: '${rawDub.serverName} (Dubbed • مدبلج)',
        );
      }
    }

    return null;
  }

  /// Extracts streams from Akwam (أكوام) - Supports Egyptian/Arabic Movies & Series
  Future<StreamSource?> _resolveFromAkwam(
    String arabicTitle,
    String originalTitle,
    bool isTv,
    int? season,
    int? episode, {
    int? year,
    bool preferSubbed = false,
    CancelToken? cancelToken,
  }) async {
    const mirrors = ['https://akwam.ss', 'https://akwam.day', 'https://akwams.org'];
    final queries = {arabicTitle, originalTitle};

    for (final base in mirrors) {
      if (cancelToken != null && cancelToken.isCancelled) return null;
      bool mirrorResponded200 = false;
      for (final q in queries) {
        if (cancelToken != null && cancelToken.isCancelled) return null;
        try {
          final searchUrl = '$base/search?q=${Uri.encodeComponent(q)}';
          debugPrint('[CommunityResolver] Querying Akwam: $searchUrl');
          final res = await _dio.get(searchUrl, cancelToken: cancelToken);
          debugPrint('[CommunityResolver] Akwam $base status: ${res.statusCode}');

          if (res.statusCode == 404 || res.statusCode == 403) {
          break;
        }
        if (res.statusCode == 200) {
            mirrorResponded200 = true;
            final html = res.data.toString();
            final linkPattern = isTv
                ? RegExp(r'<a[^>]+href="((?:' + RegExp.escape(base) + r')?/series/[^"]+)"([^>]*)>([\s\S]*?)</a>', caseSensitive: false)
                : RegExp(r'<a[^>]+href="((?:' + RegExp.escape(base) + r')?/movie/[^"]+)"([^>]*)>([\s\S]*?)</a>', caseSensitive: false);

            final candidates = <({String url, double score})>[];
            for (final m in linkPattern.allMatches(html)) {
              var pageUrl = m.group(1)!;
              if (!pageUrl.startsWith('http')) {
                pageUrl = '$base$pageUrl';
              }
              final attrs = m.group(2) ?? '';
              final inner = m.group(3) ?? '';
              final titleAttr = RegExp(r'''title=["']([^"']+)["']''', caseSensitive: false).firstMatch(attrs)?.group(1) ?? '';
              final innerText = inner.replaceAll(RegExp(r'<[^>]*>'), ' ').trim();

              // Clean slug from URL: /movie/355/إكس-لارج -> "إكس لارج"
              final uri = Uri.tryParse(pageUrl);
              final slug = (uri != null && uri.pathSegments.isNotEmpty)
                  ? uri.pathSegments.last.replaceAll('-', ' ')
                  : '';

              final candidateTitle = titleAttr.isNotEmpty
                  ? titleAttr
                  : (slug.isNotEmpty ? slug : innerText);

              final matchIdx = m.start;
              final contextSnippet = html.substring(
                matchIdx > 300 ? matchIdx - 300 : 0,
                (matchIdx + 600 < html.length) ? matchIdx + 600 : html.length,
              );

              final score = ArabicTextMatcher.scoreCandidate(
                query: q,
                candidateTitle: candidateTitle,
                fullContext: '$innerText $slug $contextSnippet',
                releaseYear: year,
                isTv: isTv,
                episode: episode,
                preferSubbed: preferSubbed,
              );

              if (score >= 0.5) {
                candidates.add((url: pageUrl, score: score));
              }
            }

            if (candidates.isEmpty) {
              debugPrint('[CommunityResolver] Akwam: No title match for "$q" on $base');
              continue;
            }

            candidates.sort((a, b) => b.score.compareTo(a.score));
            final pageUrl = candidates.first.url;
            debugPrint('[CommunityResolver] Akwam matched ${isTv ? "series" : "movie"} page: $pageUrl (score: ${candidates.first.score.toStringAsFixed(2)})');

              if (!isTv) {
                final movieRes = await _dio.get(pageUrl, cancelToken: cancelToken);
                if (movieRes.statusCode == 200) {
                  final stream = await _extractAkwamWatchPage(
                    movieRes.data.toString(),
                    base,
                    serverName: 'Akwam Direct (1080p)',
                    cancelToken: cancelToken,
                  );
                  if (stream != null) return stream;
                }
              } else if (episode != null) {
                // 2. Fetch series page and find episode link with exact digit boundary
                final seriesRes = await _dio.get(pageUrl, cancelToken: cancelToken);
                if (seriesRes.statusCode == 200) {
                  final seriesHtml = seriesRes.data.toString();
                  final epStr = episode.toString();
                  final epRegex = RegExp(
                    r'href="(' + RegExp.escape(base) + r'/episode/[^"]*(?:الحلقة|episode)[^"]*(?<!\d)' + epStr + r'(?!\d)[^"]*)"',
                    caseSensitive: false,
                  );

                  var epMatch = epRegex.firstMatch(seriesHtml);
                  epMatch ??= RegExp(
                    r'href="([^"]*/episode/[^"]*(?:الحلقة|episode)[^"]*(?<!\d)' + epStr + r'(?!\d)[^"]*)"',
                    caseSensitive: false,
                  ).firstMatch(seriesHtml);

                  if (epMatch != null) {
                    final rawEp = epMatch.group(1)!;
                    final epUrl = rawEp.startsWith('http') ? rawEp : '$base$rawEp';
                    debugPrint('[CommunityResolver] Akwam found episode page: $epUrl');

                    final epRes = await _dio.get(epUrl, cancelToken: cancelToken);
                    if (epRes.statusCode == 200) {
                      final stream = await _extractAkwamWatchPage(
                        epRes.data.toString(),
                        base,
                        serverName: 'Akwam Series Direct (1080p)',
                        cancelToken: cancelToken,
                      );
                      if (stream != null) return stream;
                    }
                  }
                }
              }
            }
          } catch (e) {
          if (e is DioException && e.type == DioExceptionType.cancel) return null;
          debugPrint('[CommunityResolver] Akwam error on $base: $e');
        }
      }
      if (mirrorResponded200) break;
    }
    return null;
  }

  Future<StreamSource?> _extractAkwamWatchPage(
    String pageHtml,
    String base, {
    required String serverName,
    CancelToken? cancelToken,
  }) async {
    final watchMatch = RegExp(r'href="(' + RegExp.escape(base) + r'/watch/[^"]+)"').firstMatch(pageHtml) ??
        RegExp(r'href="([^"]*/watch/[^"]+)"').firstMatch(pageHtml);
    if (watchMatch == null) return null;

    final rawWatch = watchMatch.group(1)!;
    final watchUrl = rawWatch.startsWith('http') ? rawWatch : '$base$rawWatch';
    debugPrint('[CommunityResolver] Akwam found watch page: $watchUrl');

    final watchRes = await _dio.get(watchUrl, cancelToken: cancelToken);
    if (watchRes.statusCode != 200) return null;

    final watchHtml = watchRes.data.toString();
    final videoMatch = RegExp(r'''<source[^>]+src=["'](https?://[^"']+\.mp4[^"']*)["']''', caseSensitive: false).firstMatch(watchHtml) ??
        RegExp(r'''<video[^>]+src=["'](https?://[^"']+\.mp4[^"']*)["']''', caseSensitive: false).firstMatch(watchHtml) ??
        RegExp(r'''(?:contentUrl|contentURL)["']\s*:\s*["'](https?://[^"']+\.mp4[^"']*)["']''', caseSensitive: false).firstMatch(watchHtml) ??
        RegExp(r'''href=["'](https?://[^"']+\.mp4[^"']*)["']''', caseSensitive: false).firstMatch(watchHtml);
    if (videoMatch == null) return null;

    final streamUrl = videoMatch.group(1)!;
    debugPrint('[CommunityResolver] Akwam extracted direct stream: $streamUrl');
    return StreamSource(
      url: streamUrl,
      serverName: serverName,
      quality: '1080p',
      headers: {
        'User-Agent': ApiClient.defaultUserAgent,
        'Referer': '$base/',
      },
    );
  }

  /// Extracts streams from ArabSeed (عرب سيد) - Supports Hollywood Movies & US Shows
  Future<StreamSource?> _resolveFromArabseed(
    String arabicTitle,
    String originalTitle,
    bool isTv,
    int? season,
    int? episode, {
    int? year,
    bool preferSubbed = false,
    CancelToken? cancelToken,
  }) async {
    const base = 'https://m.arabseed.show';
    final queries = {originalTitle, arabicTitle};

    for (final q in queries) {
      if (cancelToken != null && cancelToken.isCancelled) return null;
      try {
        final searchUrl = '$base/search?q=${Uri.encodeComponent(q)}';
        debugPrint('[CommunityResolver] Querying ArabSeed: $searchUrl');
        final res = await _dio.get(searchUrl, cancelToken: cancelToken);
        debugPrint('[CommunityResolver] ArabSeed status: ${res.statusCode}');

        if (res.statusCode == 404 || res.statusCode == 403) {
          break;
        }
        if (res.statusCode == 200) {
          final html = res.data.toString();
          final linkPattern = RegExp(r'<a[^>]+href="([^"]+)"([^>]*)>([\s\S]*?)</a>', caseSensitive: false);
          final candidates = <({String url, double score})>[];

          for (final m in linkPattern.allMatches(html)) {
            final rawHref = m.group(1)!;
            final attrs = m.group(2) ?? '';
            final inner = m.group(3) ?? '';

            // Ensure this is a media post link (e.g. contains post class, /watch/, /post/, etc.)
            if (!attrs.contains('post') && !rawHref.contains('/post/') && !rawHref.contains('/watch/') && !rawHref.contains('/movie/') && !rawHref.contains('/series/')) {
              continue;
            }
            final pageUrl = rawHref.startsWith('http') ? rawHref : '$base$rawHref';

            final titleAttr = RegExp(r'''title=["']([^"']+)["']''', caseSensitive: false).firstMatch(attrs)?.group(1) ?? '';
            final innerText = inner.replaceAll(RegExp(r'<[^>]*>'), ' ').trim();
            final uri = Uri.tryParse(pageUrl);
            final slug = (uri != null && uri.pathSegments.isNotEmpty)
                ? uri.pathSegments.last.replaceAll('-', ' ')
                : '';
            final candidateTitle = titleAttr.isNotEmpty ? titleAttr : (slug.isNotEmpty ? slug : innerText);

            final matchIdx = m.start;
            final contextSnippet = html.substring(
              matchIdx > 300 ? matchIdx - 300 : 0,
              (matchIdx + 600 < html.length) ? matchIdx + 600 : html.length,
            );

            final score = ArabicTextMatcher.scoreCandidate(
              query: q,
              candidateTitle: candidateTitle,
              fullContext: '$innerText $slug $contextSnippet',
              releaseYear: year,
              isTv: isTv,
              episode: episode,
              preferSubbed: preferSubbed,
            );

            if (score >= 0.5) {
              candidates.add((url: pageUrl, score: score));
            }
          }

          if (candidates.isNotEmpty) {
            candidates.sort((a, b) => b.score.compareTo(a.score));
            final pageUrl = candidates.first.url;
            debugPrint('[CommunityResolver] ArabSeed matched post: $pageUrl (score: ${candidates.first.score.toStringAsFixed(2)})');
            final stream = await _extractFromPage(pageUrl, cancelToken: cancelToken);
            if (stream != null) return stream;
          } else {
            debugPrint('[CommunityResolver] ArabSeed: No matching post for "$q"');
          }
        }
      } catch (e) {
        if (e is DioException && e.type == DioExceptionType.cancel) return null;
        debugPrint('[CommunityResolver] ArabSeed error: $e');
      }
    }
    return null;
  }

  /// Inspects a video page or iframe to extract direct playable m3u8 or mp4 streams
  Future<StreamSource?> _extractFromPage(String pageUrl, {CancelToken? cancelToken}) async {
    if (cancelToken != null && cancelToken.isCancelled) return null;
    try {
      final res = await _dio.get(
        pageUrl,
        cancelToken: cancelToken,
        options: Options(
          headers: {
            'User-Agent': ApiClient.defaultUserAgent,
            'Referer': pageUrl,
          },
        ),
      );

      if (res.statusCode != 200) return null;
      final html = res.data.toString();

      // 1. Check for Esheqq WordPress post ID (loads dedicated embed page /embed/$postId/$server/)
      final postIdMatch = RegExp(r'''(?:postid-(\d+)|\?p=(\d+)|shortlink['"]\s*href=['"][^'"]*[?&]p=(\d+))''').firstMatch(html);
      if (postIdMatch != null) {
        final postId = postIdMatch.group(1) ?? postIdMatch.group(2) ?? postIdMatch.group(3);
        if (postId != null) {
          final uri = Uri.parse(pageUrl);
          for (int serverIndex = 1; serverIndex <= 3; serverIndex++) {
            final embedPageUrl = '${uri.scheme}://${uri.host}/embed/$postId/$serverIndex/';
            debugPrint('[CommunityResolver] Fetching Esheqq embed page: $embedPageUrl');
            try {
              final embedRes = await _dio.get(
                embedPageUrl,
                cancelToken: cancelToken,
                options: Options(headers: {'Referer': pageUrl, 'User-Agent': ApiClient.defaultUserAgent}),
              );
              if (embedRes.statusCode == 200) {
                final embedHtml = embedRes.data.toString();
                final embedIframeMatch = RegExp(r'''<iframe[^>]+src=["'](https?://[^"']+)["']''').firstMatch(embedHtml);
                if (embedIframeMatch != null) {
                  final iframeUrl = embedIframeMatch.group(1)!;
                  debugPrint('[CommunityResolver] Found Esheqq iframe: $iframeUrl');
                  if (_cyberlockerResolver.canHandle(iframeUrl)) {
                    final stream = await _cyberlockerResolver.extract(iframeUrl, cancelToken: cancelToken);
                    if (stream != null) return stream;
                  }
                }
              }
            } catch (e) {
              debugPrint('[CommunityResolver] Error fetching Esheqq embed page server $serverIndex: $e');
            }
          }
        }
      }

      // 2. Check for Qesset base64 post payload (contains Turkish cyberlocker IDs)
      final postMatch = RegExp(r'''post=([A-Za-z0-9+/=]+)''').firstMatch(html);
      if (postMatch != null) {
        try {
          final payloadBytes = base64Decode(postMatch.group(1)!);
          final decodedJson = jsonDecode(utf8.decode(payloadBytes)) as Map<String, dynamic>;
          final servers = decodedJson['servers'] as List<dynamic>?;

          if (servers != null && servers.isNotEmpty) {
            // First pass: try clean direct cyberlocker embeds
            for (final s in servers) {
              if (cancelToken != null && cancelToken.isCancelled) return null;
              if (s is! Map<String, dynamic>) continue;
              final sId = (s['id'] ?? '').toString().trim();
              if (sId.startsWith('http') && _cyberlockerResolver.canHandle(sId)) {
                final stream = await _cyberlockerResolver.extract(sId, cancelToken: cancelToken);
                if (stream != null) return stream;
              }
            }

            // Second pass: JWPlayer and embed mirrors
            for (final s in servers) {
              if (cancelToken != null && cancelToken.isCancelled) return null;
              if (s is! Map<String, dynamic>) continue;
              final sName = (s['name'] ?? '').toString().toLowerCase();
              final sId = (s['id'] ?? '').toString().trim();
              if (sId.isEmpty) continue;

              String? embedUrl;
              if (sName.contains('arab') || sName.contains('المشغل الأول')) {
                embedUrl = 'https://v.turkvearab.com/embed-$sId.html';
              } else if (sName.contains('estream') || sName.contains('turk') || sName.contains('المشغل الثاني')) {
                embedUrl = 'https://arabveturk.com/embed-$sId.html';
              } else if (sName.contains('red') || sName.contains('المشغل السادس')) {
                embedUrl = 'https://iplayerhls.com/e/$sId';
              } else if (sId.startsWith('http')) {
                embedUrl = sId;
              }

              if (embedUrl != null) {
                final stream = await _extractEmbedStream(embedUrl, serverLabel: sName, cancelToken: cancelToken);
                if (stream != null) return stream;
              }
            }
          }
        } catch (e) {
          debugPrint('Error parsing Qesset base64 servers payload: $e');
        }
      }

      if (cancelToken != null && cancelToken.isCancelled) return null;

      // 2. Scan iframes and direct links for Universal Cyberlocker hosts (Uqload, Vidmoly, Streamwish, Doodstream)
      final iframeRegex = RegExp(r'''(?:<iframe[^>]+src|<a[^>]+href)=["'](https?://[^"']+)["']''');
      for (final m in iframeRegex.allMatches(html)) {
        if (cancelToken != null && cancelToken.isCancelled) return null;
        final link = m.group(1)!;
        if (_cyberlockerResolver.canHandle(link)) {
          final stream = await _cyberlockerResolver.extract(link, cancelToken: cancelToken);
          if (stream != null) return stream;
        }
      }

      // 3. Check for Turkvearab / Arabveturk / Iplayer direct iframes
      final turkishEmbedRegex = RegExp(r'''src=["'](https?://(?:v\.turkvearab\.com|arabveturk\.com|iplayerhls\.com)/[^"']+)["']''');
      final turkishMatch = turkishEmbedRegex.firstMatch(html);
      if (turkishMatch != null) {
        final stream = await _extractEmbedStream(turkishMatch.group(1)!, cancelToken: cancelToken);
        if (stream != null) return stream;
      }

      // 4. Direct HTML5 video / m3u8 in page
      final directMedia = PackerJsUnpacker.extractMediaUrl(html);
      if (directMedia != null && directMedia.isNotEmpty) {
        return StreamSource(
          url: directMedia,
          serverName: 'Direct HighSpeed',
          quality: '1080p',
          headers: {'Referer': pageUrl, 'User-Agent': ApiClient.defaultUserAgent},
        );
      }
    } catch (e) {
      if (e is DioException && e.type == DioExceptionType.cancel) return null;
      debugPrint('Error inspecting page $pageUrl: $e');
    }
    return null;
  }

  /// Generic embed extractor for Turkvearab, Arabveturk, and similar JWPlayer hosts
  Future<StreamSource?> _extractEmbedStream(String embedUrl, {String? serverLabel, CancelToken? cancelToken}) async {
    if (cancelToken != null && cancelToken.isCancelled) return null;
    try {
      final res = await _dio.get(
        embedUrl,
        cancelToken: cancelToken,
        options: Options(
          headers: {
            'User-Agent': ApiClient.defaultUserAgent,
            'Referer': embedUrl,
          },
        ),
      );

      if (res.statusCode == 200) {
        final html = res.data.toString();
        final mediaUrl = PackerJsUnpacker.extractMediaUrl(html);
        if (mediaUrl != null && mediaUrl.isNotEmpty) {
          final headers = buildPlaybackHeaders(null, mediaUrl);
          if (!headers.containsKey('Referer')) {
            if (embedUrl.contains('mwdy')) {
              headers['Referer'] = 'https://mwdy.cc/';
              headers['Origin'] = 'https://mwdy.cc';
            } else if (embedUrl.contains('turkvearab')) {
              headers['Referer'] = 'https://v.turkvearab.com/';
              headers['Origin'] = 'https://v.turkvearab.com';
            } else {
              headers['Referer'] = embedUrl;
            }
          }

          final server = serverLabel != null && serverLabel.isNotEmpty
              ? 'Qesset ($serverLabel)'
              : 'Turkish Drama HD';
          return StreamSource(
            url: mediaUrl,
            serverName: server,
            quality: '1080p',
            headers: headers,
          );
        }
      }
    } catch (e) {
      if (e is DioException && e.type == DioExceptionType.cancel) return null;
      debugPrint('Extract embed stream failed for $embedUrl: $e');
    }
    return null;
  }
}
