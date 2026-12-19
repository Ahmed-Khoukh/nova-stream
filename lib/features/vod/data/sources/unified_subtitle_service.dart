import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'open_subtitles_service.dart';
import 'subdl_service.dart';
import 'tmdb_service.dart';

/// Unified facade for orchestrating and caching Arabic subtitles across
/// SubDL and OpenSubtitles. Automatically handles TMDB->IMDb resolution
/// and local caching of .srt files for instant libmpv playback.
class UnifiedSubtitleService {
  final TmdbService tmdbService;
  final OpenSubtitlesService _openSubtitlesService;
  final SubdlService _subdlService;
  final Dio _dio;

  static const int _maxCacheEntries = 50;

  // In-memory cache for resolved subtitle lists: "tmdbId:isTv:season:episode"
  final Map<String, List<SubtitleItem>> _memoryCache = {};
  bool _didPruneTempCache = false;

  UnifiedSubtitleService({
    required this.tmdbService,
    OpenSubtitlesService? openSubtitlesService,
    SubdlService? subdlService,
    Dio? dio,
  })  : _openSubtitlesService = openSubtitlesService ?? OpenSubtitlesService(),
        _subdlService = subdlService ?? SubdlService(),
        _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 3),
                receiveTimeout: const Duration(seconds: 4),
              ),
            );

  void _putCache(String key, List<SubtitleItem> items) {
    if (_memoryCache.length >= _maxCacheEntries && !_memoryCache.containsKey(key)) {
      _memoryCache.remove(_memoryCache.keys.first);
    }
    _memoryCache[key] = items;
  }

  /// Rejects empty payloads, ZIP archives, and HTML error pages before caching as .srt/.vtt.
  @visibleForTesting
  static bool isValidSubtitleBytes(List<int> bytes) {
    if (bytes.length < 10) return false;
    if (bytes[0] == 0x50 && bytes[1] == 0x4B) return false; // PK zip header
    final headLen = bytes.length < 128 ? bytes.length : 128;
    final head = utf8.decode(bytes.sublist(0, headLen), allowMalformed: true).trimLeft().toLowerCase();
    if (head.startsWith('<!doctype') ||
        head.startsWith('<html') ||
        head.startsWith('<head') ||
        head.startsWith('<body')) {
      return false;
    }
    return true;
  }

  /// Resolves the best Arabic subtitles for a media item.
  /// Works across Hollywood films, Turkish series, Anime, and K-Drama.
  Future<List<SubtitleItem>> getArabicSubtitles({
    required int tmdbId,
    required bool isTv,
    int? season,
    int? episode,
    String? explicitImdbId,
    CancelToken? cancelToken,
  }) async {
    final cacheKey = '$tmdbId:$isTv:${season ?? 0}:${episode ?? 0}';
    if (_memoryCache.containsKey(cacheKey)) {
      return _memoryCache[cacheKey]!;
    }

    try {
      // 1. Resolve IMDb ID (needed for OpenSubtitles and some SubDL queries)
      String? resolvedImdbId = explicitImdbId;
      if (resolvedImdbId == null || resolvedImdbId.isEmpty) {
        resolvedImdbId = await tmdbService
            .getImdbId(tmdbId, isTv: isTv)
            .timeout(const Duration(milliseconds: 1500), onTimeout: () => null);
      }

      // 2. Try SubDL first if configured
      if (_subdlService.apiKey != null && _subdlService.apiKey!.isNotEmpty) {
        final subdlSubs = await _subdlService
            .getSubtitles(
              tmdbId: tmdbId,
              imdbId: resolvedImdbId,
              isTv: isTv,
              season: season,
              episode: episode,
              language: 'ar',
              cancelToken: cancelToken,
            )
            .timeout(const Duration(seconds: 3), onTimeout: () => []);

        if (subdlSubs.isNotEmpty) {
          _putCache(cacheKey, subdlSubs);
          return subdlSubs;
        }
      }

      // 3. Fallback to OpenSubtitles v3 (100% free, no API key required)
      if (resolvedImdbId != null && resolvedImdbId.isNotEmpty) {
        final openSubs = await _openSubtitlesService
            .getArabicSubtitles(
              imdbId: resolvedImdbId,
              isTv: isTv,
              season: season,
              episode: episode,
              cancelToken: cancelToken,
            )
            .timeout(const Duration(seconds: 4), onTimeout: () => []);

        if (openSubs.isNotEmpty) {
          _putCache(cacheKey, openSubs);
          return openSubs;
        }
      }
    } catch (e) {
      if (e is DioException && e.type == DioExceptionType.cancel) return [];
      debugPrint('[UnifiedSubtitleService] Resolution error: $e');
    }

    return [];
  }

  /// Downloads a remote subtitle file to the local cache directory and returns
  /// the local file path. This ensures media_kit can load it directly without
  /// remote latency, SSL, or CORS issues on TV boxes.
  Future<String?> downloadSubtitleToLocal(SubtitleItem item, {CancelToken? cancelToken}) async {
    try {
      final tempDir = await getTemporaryDirectory();
      if (!_didPruneTempCache) {
        _didPruneTempCache = true;
        await _pruneOldSubtitles(tempDir);
      }
      final fileKey = md5.convert(utf8.encode(item.id)).toString();
      final localFile = File('${tempDir.path}/subtitle_$fileKey.srt');

      // If already downloaded and valid, return immediately; self-heal corrupted cache files.
      if (await localFile.exists() && (await localFile.length()) > 50) {
        final existingHead = await localFile.openRead(0, 128).expand((chunk) => chunk).toList();
        if (isValidSubtitleBytes(existingHead)) {
          return localFile.path;
        }
        await localFile.delete();
      }

      final res = await _dio
          .get<List<int>>(
            item.url,
            cancelToken: cancelToken,
            options: Options(
              responseType: ResponseType.bytes,
              followRedirects: true,
              validateStatus: (status) => status == 200,
            ),
          )
          .timeout(const Duration(seconds: 4));

      final bytes = res.data;
      if (bytes != null && bytes.isNotEmpty) {
        if (!isValidSubtitleBytes(bytes)) {
          debugPrint('[UnifiedSubtitleService] Rejected invalid subtitle payload for ${item.url}');
          return null;
        }
        await localFile.writeAsBytes(bytes, flush: true);
        return localFile.path;
      }
    } catch (e) {
      if (e is DioException && e.type == DioExceptionType.cancel) return null;
      debugPrint('[UnifiedSubtitleService] Failed to download subtitle to local: $e');
    }
    // Fallback to remote URL if local download fails
    return item.url;
  }

  Future<void> _pruneOldSubtitles(Directory tempDir) async {
    try {
      final cutoff = DateTime.now().subtract(const Duration(days: 7));
      final kept = <(File file, DateTime modified)>[];
      await for (final entity in tempDir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.isNotEmpty ? entity.uri.pathSegments.last : '';
        if (!name.startsWith('subtitle_') || !name.endsWith('.srt')) continue;
        final modified = (await entity.stat()).modified;
        if (modified.isBefore(cutoff)) {
          await entity.delete();
        } else {
          kept.add((entity, modified));
        }
      }
      if (kept.length > 30) {
        kept.sort((a, b) => a.$2.compareTo(b.$2));
        for (var i = 0; i < kept.length - 30; i++) {
          await kept[i].$1.delete();
        }
      }
    } catch (_) {}
  }
}
