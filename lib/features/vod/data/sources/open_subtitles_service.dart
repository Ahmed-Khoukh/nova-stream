import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../../../../core/network/api_client.dart';

/// Representation of an external subtitle track from OpenSubtitles or SubDL.
class SubtitleItem {
  final String id;
  final String url;
  final String lang;
  final String? fileName;
  final String? releaseName;

  const SubtitleItem({
    required this.id,
    required this.url,
    required this.lang,
    this.fileName,
    this.releaseName,
  });

  String get languageName {
    switch (lang.toLowerCase()) {
      case 'ara':
      case 'ar':
        return 'العربية (Arabic)';
      case 'eng':
      case 'en':
        return 'English';
      case 'tur':
      case 'tr':
        return 'Türkçe (Turkish)';
      case 'fre':
      case 'fr':
        return 'Français (French)';
      case 'spa':
      case 'es':
        return 'Español (Spanish)';
      default:
        return lang.toUpperCase();
    }
  }

  /// Clean display title for TV OSD selector
  String get displayTitle {
    final name = fileName ?? releaseName;
    if (name != null && name.isNotEmpty) {
      // Clean up common noise for TV screen readability
      final clean = name.replaceAll(RegExp(r'\.(?:srt|vtt)$', caseSensitive: false), '');
      return clean.length > 40 ? '${clean.substring(0, 37)}...' : clean;
    }
    return '$languageName Subtitle';
  }

  SubtitleItem copyWith({
    String? id,
    String? url,
    String? lang,
    String? fileName,
    String? releaseName,
  }) {
    return SubtitleItem(
      id: id ?? this.id,
      url: url ?? this.url,
      lang: lang ?? this.lang,
      fileName: fileName ?? this.fileName,
      releaseName: releaseName ?? this.releaseName,
    );
  }
}

/// Fetches synchronized external subtitles (Arabic, English, Turkish) from open Stremio/OpenSubtitles v3.
class OpenSubtitlesService {
  final Dio _dio;
  static const String _baseUrl = 'https://opensubtitles-v3.strem.io';

  OpenSubtitlesService({Dio? customDio})
      : _dio = customDio ??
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

  /// Fetches all subtitles for an IMDb media item.
  Future<List<SubtitleItem>> getSubtitles({
    required String imdbId,
    bool isTv = false,
    int? season,
    int? episode,
    CancelToken? cancelToken,
  }) async {
    final cleanImdbId = imdbId.trim();
    if (cleanImdbId.isEmpty) return [];

    try {
      final path = isTv && season != null && episode != null
          ? '/subtitles/series/$cleanImdbId:$season:$episode.json'
          : '/subtitles/movie/$cleanImdbId.json';

      final response = await _dio.get(
        '$_baseUrl$path',
        cancelToken: cancelToken,
      );

      final data = response.data;
      if (data is Map<String, dynamic>) {
        final list = data['subtitles'] as List<dynamic>?;
        if (list != null && list.isNotEmpty) {
          final items = <SubtitleItem>[];
          for (final item in list) {
            if (item is! Map<String, dynamic>) continue;
            final url = item['url'] as String?;
            final lang = item['lang'] as String?;
            if (url == null || lang == null) continue;

            items.add(
              SubtitleItem(
                id: item['id']?.toString() ?? url,
                url: url,
                lang: lang,
                fileName: item['subtitleFileName'] as String?,
                releaseName: item['movieReleaseName'] as String?,
              ),
            );
          }
          return items;
        }
      }
    } catch (e) {
      if (e is DioException && e.type == DioExceptionType.cancel) return [];
      debugPrint('[OpenSubtitlesService] error: $e');
    }
    return [];
  }

  /// Convenience method that fetches and ranks Arabic subtitles specifically.
  Future<List<SubtitleItem>> getArabicSubtitles({
    required String imdbId,
    bool isTv = false,
    int? season,
    int? episode,
    CancelToken? cancelToken,
  }) async {
    final all = await getSubtitles(
      imdbId: imdbId,
      isTv: isTv,
      season: season,
      episode: episode,
      cancelToken: cancelToken,
    );

    final arabicList = all.where((s) {
      final l = s.lang.toLowerCase();
      return l == 'ara' || l == 'ar';
    }).toList();

    // Rank WEB-DL / WEBRip / BluRay first since they match standard digital streams
    arabicList.sort((a, b) {
      final aText = '${a.fileName ?? ""} ${a.releaseName ?? ""}'.toLowerCase();
      final bText = '${b.fileName ?? ""} ${b.releaseName ?? ""}'.toLowerCase();

      int score(String text) {
        if (text.contains('web-dl') || text.contains('webdl')) return 4;
        if (text.contains('webrip') || text.contains('web')) return 3;
        if (text.contains('bluray') || text.contains('bdrip')) return 2;
        if (text.contains('hdrip')) return 1;
        return 0;
      }

      return score(bText).compareTo(score(aText));
    });

    return arabicList;
  }
}
