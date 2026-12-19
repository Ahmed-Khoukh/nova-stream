import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import '../models/tmdb_media_item.dart';

class TmdbService {
  final Dio _dio;
  final String _apiKey;

  static const String _baseUrl = 'https://api.themoviedb.org/3';
  // shortcut: dev fallback key in source; pass --dart-define-from-file and remove defaultValue before public release.
  static const String defaultApiKey = String.fromEnvironment(
    'TMDB_API_KEY',
    defaultValue: '2dca580c2a14b55200e784d157207b4d',
  );

  TmdbService({Dio? dio, String? apiKey})
      : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: _baseUrl,
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(seconds: 15),
                headers: {
                  'Accept': 'application/json',
                  'User-Agent': 'NovaStream/1.0',
                },
              ),
            ),
        _apiKey = apiKey ?? defaultApiKey;

  static const int _maxCacheEntries = 200;

  final Map<String, String> _imdbCache = {};
  final Map<String, String> _arabicTitleCache = {};
  final Map<String, Set<String>> _aliasCache = {};
  final Map<String, ({int? runtime, String? status, String? digitalReleaseDate, String? originalLanguage})>
      _detailsCache = {};
  final Map<int, int> _seasonCountCache = {};
  final Map<String, List<TmdbEpisode>> _episodesCache = {};

  void _cachePut<K, V>(Map<K, V> cache, K key, V value) {
    if (!cache.containsKey(key) && cache.length >= _maxCacheEntries) {
      cache.remove(cache.keys.first);
    }
    cache[key] = value;
  }

  /// Fetches rich media details (runtime, status, digital release date, original language) with in-memory caching.
  Future<({int? runtime, String? status, String? digitalReleaseDate, String? originalLanguage})> getMediaDetails(
    int tmdbId, {
    required bool isTv,
  }) async {
    final cacheKey = '${isTv ? 'tv' : 'movie'}_$tmdbId';
    if (_detailsCache.containsKey(cacheKey)) {
      return _detailsCache[cacheKey]!;
    }

    try {
      final endpoint = isTv ? '$_baseUrl/tv/$tmdbId' : '$_baseUrl/movie/$tmdbId';
      final response = await _dio.get(
        endpoint,
        queryParameters: {
          'api_key': _apiKey,
          if (!isTv) 'append_to_response': 'release_dates',
        },
      );

      final data = response.data as Map<String, dynamic>? ?? {};
      final originalLanguage = data['original_language']?.toString();
      int? runtime;
      if (data['runtime'] is num) {
        runtime = (data['runtime'] as num).toInt();
      } else if (data['episode_run_time'] is List && (data['episode_run_time'] as List).isNotEmpty) {
        final first = (data['episode_run_time'] as List).first;
        if (first is num) runtime = first.toInt();
      }

      final status = data['status']?.toString();
      String? digitalReleaseDate;

      if (!isTv && data['release_dates'] is Map<String, dynamic>) {
        final results = (data['release_dates']['results'] as List<dynamic>? ?? []);
        Map<String, dynamic>? countryData;
        for (final r in results) {
          if (r is Map<String, dynamic> && r['iso_3166_1'] == 'US') {
            countryData = r;
            break;
          }
        }
        if (countryData == null && results.isNotEmpty) {
          final first = results.first;
          if (first is Map<String, dynamic>) countryData = first;
        }

        if (countryData != null) {
          final relDates = countryData['release_dates'] as List<dynamic>? ?? [];
          for (final rd in relDates) {
            if (rd is Map<String, dynamic>) {
              final type = rd['type'] as int?;
              if (type == 4 || type == 5) {
                final d = rd['release_date']?.toString();
                if (d != null && d.isNotEmpty) {
                  digitalReleaseDate = d.substring(0, math.min(10, d.length));
                  break;
                }
              }
            }
          }
        }
      }

      final result = (
        runtime: runtime,
        status: status,
        digitalReleaseDate: digitalReleaseDate,
        originalLanguage: originalLanguage,
      );
      _cachePut(_detailsCache, cacheKey, result);
      return result;
    } catch (e) {
      debugPrint('[TmdbService] getMediaDetails error for $tmdbId: $e');
      return (runtime: null, status: null, digitalReleaseDate: null, originalLanguage: null);
    }
  }

  /// Retrieves all official worldwide aliases, translations, and alternate titles
  /// for a movie or TV show to allow 100% accurate multilingual fuzzy matching.
  Future<Set<String>> getVerifiedAliases(
    int tmdbId, {
    required bool isTv,
    String? primaryTitle,
    String? originalTitle,
  }) async {
    final cacheKey = '${isTv ? 'tv' : 'movie'}_$tmdbId';
    if (_aliasCache.containsKey(cacheKey)) {
      return _aliasCache[cacheKey]!;
    }

    final aliases = <String>{};
    if (primaryTitle != null && primaryTitle.trim().isNotEmpty) {
      aliases.add(primaryTitle.trim());
    }
    if (originalTitle != null && originalTitle.trim().isNotEmpty) {
      aliases.add(originalTitle.trim());
    }

    try {
      final endpoint = isTv
          ? '$_baseUrl/tv/$tmdbId/alternative_titles'
          : '$_baseUrl/movie/$tmdbId/alternative_titles';
      final response = await _dio.get(
        endpoint,
        queryParameters: {'api_key': _apiKey},
      );

      final list = (isTv
              ? response.data['results']
              : response.data['titles']) as List<dynamic>? ??
          [];
      for (final item in list) {
        if (item is Map<String, dynamic>) {
          final t = item['title']?.toString().trim();
          if (t != null && t.isNotEmpty) {
            aliases.add(t);
          }
        }
      }

      // Also hydrate dynamic Arabic translation
      final arabic = await getArabicTitle(tmdbId, isTv: isTv);
      if (arabic != null && arabic.isNotEmpty) {
        aliases.add(arabic);
      }
      _cachePut(_aliasCache, cacheKey, aliases);
    } catch (e) {
      debugPrint('[TmdbService] getVerifiedAliases error for $tmdbId: $e');
    }

    return aliases;
  }

  /// Dynamically retrieves official Arabic translation for any movie or TV series from TMDB.
  Future<String?> getArabicTitle(int tmdbId, {required bool isTv}) async {
    final cacheKey = '${isTv ? 'tv' : 'movie'}_$tmdbId';
    if (_arabicTitleCache.containsKey(cacheKey)) {
      return _arabicTitleCache[cacheKey];
    }

    try {
      final endpoint = isTv
          ? '$_baseUrl/tv/$tmdbId/translations'
          : '$_baseUrl/movie/$tmdbId/translations';
      final response = await _dio.get(
        endpoint,
        queryParameters: {'api_key': _apiKey},
      );

      final translations = response.data['translations'] as List<dynamic>? ?? [];
      for (final t in translations) {
        if (t is Map<String, dynamic> && t['iso_639_1'] == 'ar') {
          final data = t['data'] as Map<String, dynamic>?;
          final name = (data?['name'] ?? data?['title'] ?? '').toString().trim();
          if (name.isNotEmpty) {
            _cachePut(_arabicTitleCache, cacheKey, name);
            debugPrint('[TmdbService] Resolved dynamic Arabic translation for TMDB $tmdbId: "$name"');
            return name;
          }
        }
      }
    } catch (e) {
      debugPrint('[TmdbService] Error fetching translations for TMDB $tmdbId: $e');
    }

    return null;
  }

  /// Fetches external IMDb ID for a movie or TV show given its TMDB ID.
  Future<String?> getImdbId(int tmdbId, {required bool isTv}) async {
    final cacheKey = '${isTv ? 'tv' : 'movie'}_$tmdbId';
    if (_imdbCache.containsKey(cacheKey)) {
      return _imdbCache[cacheKey];
    }
    try {
      final endpoint = isTv
          ? '$_baseUrl/tv/$tmdbId/external_ids'
          : '$_baseUrl/movie/$tmdbId/external_ids';
      final response = await _dio.get(
        endpoint,
        queryParameters: {'api_key': _apiKey},
      );
      final imdbId = response.data['imdb_id'] as String?;
      if (imdbId != null && imdbId.isNotEmpty) {
        _cachePut(_imdbCache, cacheKey, imdbId);
        return imdbId;
      }
    } catch (e) {
      debugPrint('TmdbService.getImdbId error: $e');
    }
    return null;
  }

  List<TmdbMediaItem> _parseMediaList(List<dynamic> raw, {bool? fixedIsMovie}) {
    final list = <TmdbMediaItem>[];
    for (final item in raw) {
      if (item is! Map<String, dynamic> || item['id'] is! int) continue;
      bool isMovie;
      if (fixedIsMovie != null) {
        isMovie = fixedIsMovie;
      } else {
        final mediaType = item['media_type'];
        if (mediaType == 'movie') {
          isMovie = true;
        } else if (mediaType == 'tv') {
          isMovie = false;
        } else {
          continue;
        }
      }
      try {
        list.add(TmdbMediaItem.fromJson(item, isMovie: isMovie));
      } catch (e) {
        debugPrint('[TmdbService] Skipping malformed TMDB item: $e');
      }
    }
    return list;
  }

  Future<List<TmdbMediaItem>> getTrendingMovies() async {
    try {
      final response = await _dio.get(
        '$_baseUrl/trending/movie/day',
        queryParameters: {'api_key': _apiKey},
      );
      final results = response.data['results'] as List<dynamic>? ?? [];
      return _parseMediaList(results, fixedIsMovie: true);
    } catch (e, st) {
      debugPrint('TmdbService.getTrendingMovies error: $e\n$st');
      rethrow;
    }
  }

  Future<List<TmdbMediaItem>> getTrendingTvSeries() async {
    try {
      final response = await _dio.get(
        '$_baseUrl/trending/tv/day',
        queryParameters: {'api_key': _apiKey},
      );
      final results = response.data['results'] as List<dynamic>? ?? [];
      return _parseMediaList(results, fixedIsMovie: false);
    } catch (e, st) {
      debugPrint('TmdbService.getTrendingTvSeries error: $e\n$st');
      rethrow;
    }
  }

  /// Fetches popular Turkish drama series from TMDB with Turkish language filtering.
  Future<List<TmdbMediaItem>> getTurkishDrama() async {
    try {
      final response = await _dio.get(
        '$_baseUrl/discover/tv',
        queryParameters: {
          'api_key': _apiKey,
          'with_original_language': 'tr',
          'sort_by': 'popularity.desc',
        },
      );
      final results = response.data['results'] as List<dynamic>? ?? [];
      return _parseMediaList(results, fixedIsMovie: false);
    } catch (e, st) {
      debugPrint('TmdbService.getTurkishDrama error: $e\n$st');
      rethrow;
    }
  }

  Future<List<TmdbMediaItem>> searchMedia(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return [];

    try {
      final response = await _dio.get(
        '$_baseUrl/search/multi',
        queryParameters: {
          'api_key': _apiKey,
          'query': trimmed,
          'include_adult': false,
        },
      );
      final results = response.data['results'] as List<dynamic>? ?? [];
      return _parseMediaList(results);
    } catch (e, st) {
      debugPrint('TmdbService.searchMedia error: $e\n$st');
      rethrow;
    }
  }

  Future<int> getTvShowSeasonCount(int tvId) async {
    final cached = _seasonCountCache[tvId];
    if (cached != null) return cached;

    try {
      final response = await _dio.get(
        '$_baseUrl/tv/$tvId',
        queryParameters: {'api_key': _apiKey},
      );

      final seasons = response.data['number_of_seasons'] as int? ?? 1;
      final count = seasons > 0 ? seasons : 1;
      _cachePut(_seasonCountCache, tvId, count);
      return count;
    } catch (e) {
      debugPrint('TmdbService.getTvShowSeasonCount error: $e');
      return 1;
    }
  }

  Future<List<TmdbEpisode>> getTvSeasonEpisodes(int tvId, int seasonNumber) async {
    final cacheKey = '${tvId}_s$seasonNumber';
    final cached = _episodesCache[cacheKey];
    if (cached != null) return cached;

    try {
      final response = await _dio.get(
        '$_baseUrl/tv/$tvId/season/$seasonNumber',
        queryParameters: {'api_key': _apiKey},
      );

      final results = response.data['episodes'] as List<dynamic>? ?? [];
      final episodes = <TmdbEpisode>[];
      for (final item in results) {
        if (item is! Map<String, dynamic> || item['id'] is! int) continue;
        try {
          episodes.add(TmdbEpisode.fromJson(item));
        } catch (e) {
          debugPrint('[TmdbService] Skipping malformed episode: $e');
        }
      }
      _cachePut(_episodesCache, cacheKey, episodes);
      return episodes;
    } catch (e) {
      debugPrint('TmdbService.getTvSeasonEpisodes error: $e');
      rethrow;
    }
  }
}
