import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../../../../core/network/api_client.dart';
import '../../domain/models/stream_provider.dart';
import '../../domain/models/stream_source.dart';
import 'media_verifier.dart';
import 'tmdb_service.dart';

/// Resolves direct HTTP/HLS video streams using the open Stremio Addon Protocol.
/// Supports concurrent hedged addon queries, TMDB & IMDb dual-routing,
/// backup stream preservation, and subtitle detection.
class StremioHttpResolver implements StreamProvider {
  final Dio _dio;
  final TmdbService _tmdbService;
  final List<String> addonBaseUrls;

  @override
  String get id => 'stremio_http';

  @override
  String get name => 'Stremio Global Cloud';

  @override
  int get priority => 1;

  static const List<String> _directHttpDefaults = [
    'https://webstreamr.hayd.uk',
    'https://nuviostreams.hayd.uk',
  ];

  static List<String> resolveDefaultAddons({
    String envAddons = const String.fromEnvironment('STREMIO_ADDONS'),
  }) {
    final result = <String>[];
    for (final raw in envAddons.split(',')) {
      final clean = raw.trim().replaceAll(RegExp(r'/+$'), '');
      if (clean.startsWith('http://') || clean.startsWith('https://')) {
        if (!result.contains(clean)) result.add(clean);
      }
    }
    for (final d in _directHttpDefaults) {
      if (!result.contains(d)) result.add(d);
    }
    return result;
  }

  StremioHttpResolver({
    Dio? customDio,
    TmdbService? customTmdbService,
    List<String>? customAddons,
  })  : _dio = customDio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 5),
                receiveTimeout: const Duration(seconds: 5),
                validateStatus: (status) => status != null && status < 500,
                headers: {
                  'User-Agent': ApiClient.defaultUserAgent,
                  'Accept': 'application/json',
                },
              ),
            ),
        _tmdbService = customTmdbService ?? TmdbService(),
        addonBaseUrls = customAddons ?? resolveDefaultAddons();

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
    if (cancelToken != null && cancelToken.isCancelled) return null;

    try {
      // 1. Resolve IMDb ID with fallback to TMDB ID
      final imdbId = await _tmdbService
          .getImdbId(tmdbId, isTv: isTv)
          .timeout(const Duration(milliseconds: 1500), onTimeout: () => null);
      final queryIds = <String>[];
      if (imdbId != null && imdbId.isNotEmpty) {
        queryIds.add(imdbId);
      }
      queryIds.add('tmdb:$tmdbId');

      final s = season ?? 1;
      final ep = episode ?? 1;

      // 2. Build stream endpoints and query
      for (final id in queryIds) {
        if (cancelToken != null && cancelToken.isCancelled) return null;

        final streamPath = isTv
            ? '/stream/series/$id:$s:$ep.json'
            : '/stream/movie/$id.json';

        final source = await _queryAddonsConcurrently(
          streamPath,
          title: title,
          originalLanguage: originalLanguage,
          cancelToken: cancelToken,
        );
        if (source != null) {
          debugPrint('[StremioResolver] Resolved stream for "$title" via $id: ${source.url}');
          return source;
        }
      }
    } catch (e) {
      if (e is DioException && e.type == DioExceptionType.cancel) return null;
      debugPrint('[StremioResolver] Error resolving "$title": $e');
    }
    return null;
  }

  /// Races all configured addons in parallel to retrieve the first valid HTTP stream list.
  Future<StreamSource?> _queryAddonsConcurrently(
    String streamPath, {
    required String title,
    String? originalLanguage,
    CancelToken? cancelToken,
  }) async {
    if (addonBaseUrls.isEmpty) return null;
    if (cancelToken != null && cancelToken.isCancelled) return null;

    final completer = Completer<StreamSource?>();
    final innerCancelToken = CancelToken();

    // Propagate caller cancellation to addon requests
    if (cancelToken != null) {
      cancelToken.whenCancel.then((_) {
        if (!innerCancelToken.isCancelled) {
          innerCancelToken.cancel('caller_cancelled');
        }
      });
    }

    var pending = addonBaseUrls.length;

    for (final addon in addonBaseUrls) {
      final url = '$addon$streamPath';
      _dio
          .get(
            url,
            cancelToken: innerCancelToken,
          )
          .then((response) {
            if (completer.isCompleted) return;

            if (response.statusCode == 200 && response.data is Map<String, dynamic>) {
              final streams = response.data['streams'] as List<dynamic>?;
              if (streams != null && streams.isNotEmpty) {
                final rawCandidates = <({StreamSource source, bool isMismatched})>[];

                for (final item in streams) {
                  if (item is! Map<String, dynamic>) continue;
                  final streamUrl = item['url'] as String?;
                  if (streamUrl == null || !streamUrl.startsWith('http')) continue;

                  final rawName = (item['name'] ?? '') as String;
                  final rawTitle = (item['title'] ?? '') as String;
                  final streamTitle = rawTitle.isNotEmpty ? rawTitle : rawName;
                  final quality = _extractQuality(streamTitle);
                  final isMismatched = MediaVerifier.hasMismatchedLanguageMarker(
                    candidateTitle: streamTitle,
                    combinedContext: '$rawName $rawTitle',
                    validAliases: {title},
                    originalLanguage: originalLanguage,
                  );

                  // Extract external subtitles if present (strict Arabic preference over English)
                  String? subUrl;
                  final subs = item['subtitles'] as List<dynamic>?;
                  if (subs != null && subs.isNotEmpty) {
                    for (final sub in subs) {
                      if (sub is Map<String, dynamic> && sub['url'] != null) {
                        final lang = (sub['lang'] ?? '').toString().trim().toLowerCase();
                        final isArabic = lang == 'ar' ||
                            lang == 'ara' ||
                            lang.startsWith('ar-') ||
                            lang.contains('arabic');
                        final isEnglish = lang == 'en' ||
                            lang == 'eng' ||
                            lang.startsWith('en-') ||
                            lang.contains('english');
                        if (isArabic) {
                          subUrl = sub['url'].toString();
                          break;
                        }
                        if (isEnglish && subUrl == null) {
                          subUrl = sub['url'].toString();
                        }
                      }
                    }
                  }

                  final rawHints = item['behaviorHints'];
                  final proxyHeaders = rawHints is Map ? rawHints['proxyHeaders'] : null;
                  final reqHeadersRaw = proxyHeaders is Map ? proxyHeaders['request'] : null;
                  final headers = <String, String>{
                    'User-Agent': ApiClient.defaultUserAgent,
                  };
                  if (reqHeadersRaw is Map) {
                    for (final entry in reqHeadersRaw.entries) {
                      final k = entry.key?.toString().trim();
                      final v = entry.value?.toString().trim();
                      if (k != null && k.isNotEmpty && v != null && v.isNotEmpty) {
                        headers[k] = v;
                      }
                    }
                  }

                  rawCandidates.add((
                    source: StreamSource(
                      url: streamUrl,
                      serverName: '$name (${addon.split('//').last.split('.').first})',
                      quality: quality,
                      subtitleUrl: subUrl,
                      headers: headers,
                    ),
                    isMismatched: isMismatched,
                  ));
                }

                if (rawCandidates.isNotEmpty && !completer.isCompleted) {
                  // Prioritize original/clean releases over mismatched regional dubs
                  rawCandidates.sort((a, b) {
                    if (a.isMismatched != b.isMismatched) {
                      return a.isMismatched ? 1 : -1;
                    }
                    return 0;
                  });

                  final sortedSources = rawCandidates.map((c) => c.source).toList();
                  innerCancelToken.cancel();
                  final primary = sortedSources.first;
                  final backups = sortedSources.skip(1).take(3).toList();
                  completer.complete(primary.copyWith(backupSources: backups));
                  return;
                }
              }
            }

            pending--;
            if (pending <= 0 && !completer.isCompleted) {
              completer.complete(null);
            }
          })
          .catchError((_) {
            pending--;
            if (pending <= 0 && !completer.isCompleted) {
              completer.complete(null);
            }
          });
    }

    return completer.future;
  }

  String _extractQuality(String text) {
    final lower = text.toLowerCase();
    if (lower.contains('4k') || lower.contains('2160')) return '4K';
    if (lower.contains('1080')) return '1080p';
    if (lower.contains('720')) return '720p';
    if (lower.contains('480')) return '480p';
    return '1080p';
  }
}
