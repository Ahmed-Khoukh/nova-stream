import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../../../../core/network/api_client.dart';
import 'open_subtitles_service.dart';

/// Service for querying SubDL API (https://subdl.com).
/// Specializes in Arabic subtitle matching across Hollywood, Anime, Turkish, and K-Drama.
class SubdlService {
  final Dio _dio;
  final String? apiKey;
  static const String _baseUrl = 'https://api.subdl.com/api/v1';

  static const String defaultApiKey = String.fromEnvironment('SUBDL_API_KEY');
  // shortcut: SubDL returns .zip archives for some releases; add zip extraction when SubDL API key is enabled.

  SubdlService({
    Dio? customDio,
    String? apiKey,
  })  : apiKey = apiKey ?? defaultApiKey,
        _dio = customDio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 4),
                receiveTimeout: const Duration(seconds: 5),
                headers: {
                  'User-Agent': ApiClient.defaultUserAgent,
                  'Accept': 'application/json',
                },
              ),
            );

  /// Queries SubDL for Arabic subtitles using TMDB ID or IMDb ID.
  Future<List<SubtitleItem>> getSubtitles({
    int? tmdbId,
    String? imdbId,
    bool isTv = false,
    int? season,
    int? episode,
    String language = 'ar',
    CancelToken? cancelToken,
  }) async {
    // If no API key is configured, SubDL endpoints will reject with 403
    if (apiKey == null || apiKey!.trim().isEmpty) {
      return [];
    }

    if (tmdbId == null && (imdbId == null || imdbId.trim().isEmpty)) {
      return [];
    }

    try {
      final queryParams = <String, dynamic>{
        'api_key': apiKey!.trim(),
        'languages': language,
        'type': isTv ? 'tv' : 'movie',
        'subs_per_page': 15,
      };

      if (tmdbId != null && tmdbId > 0) {
        queryParams['tmdb_id'] = tmdbId;
      }
      if (imdbId != null && imdbId.isNotEmpty) {
        queryParams['imdb_id'] = imdbId;
      }
      if (isTv && season != null) {
        queryParams['season_number'] = season;
      }
      if (isTv && episode != null) {
        queryParams['episode_number'] = episode;
      }

      final response = await _dio.get(
        '$_baseUrl/subtitles',
        queryParameters: queryParams,
        cancelToken: cancelToken,
      );

      final data = response.data;
      if (data is Map<String, dynamic> && data['status'] == true) {
        final subtitles = (data['subtitles'] as List<dynamic>?) ??
            (data['results'] as List<dynamic>?);

        if (subtitles != null && subtitles.isNotEmpty) {
          final items = <SubtitleItem>[];
          for (final sub in subtitles) {
            if (sub is! Map<String, dynamic>) continue;
            final rawUrl = sub['url'] as String?;
            if (rawUrl == null || rawUrl.isEmpty) continue;

            final fullUrl = rawUrl.startsWith('http')
                ? rawUrl
                : 'https://dl.subdl.com$rawUrl';

            final releaseName = sub['release_name'] as String? ?? sub['name'] as String?;
            final subId = sub['sd_id']?.toString() ?? sub['id']?.toString() ?? rawUrl;

            items.add(
              SubtitleItem(
                id: 'subdl_$subId',
                url: fullUrl,
                lang: language,
                fileName: releaseName,
              ),
            );
          }

          return items;
        }
      }
    } catch (e) {
      if (e is DioException && e.type == DioExceptionType.cancel) return [];
      debugPrint('[SubdlService] Query error: $e');
    }

    return [];
  }
}
