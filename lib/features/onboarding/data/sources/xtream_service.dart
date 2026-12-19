import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../../../../core/models/parsed_stream_item.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/network/network_exceptions.dart';
import '../../domain/models/playlist_source.dart';

/// Models Xtream account profile info.
class XtreamAccountInfo {
  final String username;
  final String status;
  final DateTime? expirationDate;
  final int maxConnections;
  final String serverUrl;

  const XtreamAccountInfo({
    required this.username,
    required this.status,
    this.expirationDate,
    required this.maxConnections,
    required this.serverUrl,
  });
}

/// Models an individual episode returned by `get_series_info`.
class XtreamEpisode {
  final String id;
  final int episodeNum;
  final String title;
  final String containerExtension;

  const XtreamEpisode({
    required this.id,
    required this.episodeNum,
    required this.title,
    required this.containerExtension,
  });

  String get streamUrl => 'xtream://series/$id.$containerExtension';
}

List<ParsedStreamItem> _parseXtreamStreamsIsolate(Map<String, dynamic> args) {
  final rawData = args['data'];
  final prefix = args['prefix'] as String;
  final type = StreamType.values[args['typeIndex'] as int];

  final dynamic decoded;
  if (rawData is String) {
    final trimmed = rawData.trim();
    if (trimmed.isEmpty) return const [];
    decoded = json.decode(trimmed);
  } else {
    decoded = rawData;
  }

  if (decoded is! List) return const [];

  final items = <ParsedStreamItem>[];
  for (final entry in decoded) {
    if (entry is! Map) continue;

    final rawId = (type == StreamType.series ? entry['series_id'] : entry['stream_id'])?.toString().trim() ?? '';
    if (rawId.isEmpty) continue;

    final rawTitle = entry['name']?.toString().trim();
    final catId = entry['category_id']?.toString() ?? '0';

    if (type == StreamType.live) {
      final logo = entry['stream_icon']?.toString();
      items.add(
        ParsedStreamItem(
          id: 'xt_${prefix}_live_$rawId',
          title: (rawTitle != null && rawTitle.isNotEmpty) ? rawTitle : 'Untitled Channel',
          streamUrl: 'xtream://live/$rawId.ts',
          logoUrl: (logo != null && logo.isNotEmpty) ? logo : null,
          categoryName: catId,
          type: StreamType.live,
        ),
      );
    } else if (type == StreamType.movie) {
      final logo = entry['stream_icon']?.toString();
      final rawExt = entry['container_extension']?.toString().trim() ?? '';
      final ext = rawExt.isEmpty ? 'mp4' : rawExt;
      final rating = double.tryParse(entry['rating']?.toString() ?? '');
      items.add(
        ParsedStreamItem(
          id: 'xt_${prefix}_vod_$rawId',
          title: (rawTitle != null && rawTitle.isNotEmpty) ? rawTitle : 'Untitled Movie',
          streamUrl: 'xtream://movie/$rawId.$ext',
          logoUrl: (logo != null && logo.isNotEmpty) ? logo : null,
          categoryName: catId,
          type: StreamType.movie,
          rating: rating,
        ),
      );
    } else {
      final logo = (entry['cover'] ?? entry['stream_icon'])?.toString();
      final rating = double.tryParse(entry['rating']?.toString() ?? '');
      items.add(
        ParsedStreamItem(
          id: 'xt_${prefix}_series_$rawId',
          title: (rawTitle != null && rawTitle.isNotEmpty) ? rawTitle : 'Untitled Series',
          streamUrl: 'xtream://series_info/$rawId',
          logoUrl: (logo != null && logo.isNotEmpty) ? logo : null,
          categoryName: catId,
          type: StreamType.series,
          rating: rating,
        ),
      );
    }
  }
  return items;
}

/// XtreamService handles authentication and streaming queries against Xtream Codes API.
class XtreamService {
  final ApiClient apiClient;

  XtreamService({required this.apiClient});

  /// Normalizes server URL ensuring protocol, stripping panel script suffixes and trailing slashes.
  static String normalizeUrl(String rawUrl) {
    var url = rawUrl.trim();
    if (url.isEmpty) return '';
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'http://$url';
    }
    final qIdx = url.indexOf('?');
    if (qIdx != -1) url = url.substring(0, qIdx);
    final fIdx = url.indexOf('#');
    if (fIdx != -1) url = url.substring(0, fIdx);
    url = url.replaceAll(RegExp(r'/+$'), '');
    url = url.replaceAll(RegExp(r'/(?:player_api|get)\.php$', caseSensitive: false), '');
    return url.replaceAll(RegExp(r'/+$'), '');
  }

  /// Stable 8-char hash scoping database IDs to a specific Xtream server & account.
  static String accountPrefix(String serverUrl, String username) {
    final canonical = '${normalizeUrl(serverUrl).toLowerCase()}|${username.trim().toLowerCase()}';
    return sha256.convert(utf8.encode(canonical)).toString().substring(0, 8);
  }

  static dynamic _decodeJsonIfNeeded(dynamic data) {
    if (data is! String) return data;
    final trimmed = data.trim();
    if (trimmed.isEmpty) return null;
    try {
      return json.decode(trimmed);
    } on FormatException {
      return data;
    }
  }

  /// Reconstructs an authenticated Xtream HTTP URL from a credential-free `xtream://` reference.
  static String resolveStreamUrl(String storedUrl, PlaylistSource? session) {
    if (!storedUrl.startsWith('xtream://')) return storedUrl;
    if (session == null ||
        session.type != PlaylistType.xtream ||
        session.serverUrl == null ||
        session.username == null ||
        session.password == null) {
      return storedUrl;
    }
    final baseUrl = normalizeUrl(session.serverUrl!);
    final user = Uri.encodeComponent(session.username!);
    final pass = Uri.encodeComponent(session.password!);
    final path = storedUrl.substring('xtream://'.length);
    final slash = path.indexOf('/');
    if (slash <= 0 || slash == path.length - 1) return storedUrl;
    final kind = path.substring(0, slash);
    if (kind != 'live' && kind != 'movie' && kind != 'series') return storedUrl;
    final rest = path.substring(slash + 1);
    return '$baseUrl/$kind/$user/$pass/$rest';
  }

  /// Strips Xtream credentials from a resolved HTTP URL before writing to SQLite.
  static String toStoredStreamUrl(String url, PlaylistSource? session) {
    if (!url.startsWith('http://') && !url.startsWith('https://')) return url;
    if (session == null ||
        session.type != PlaylistType.xtream ||
        session.serverUrl == null ||
        session.username == null ||
        session.password == null) {
      return url;
    }
    final base = normalizeUrl(session.serverUrl!);
    final encUser = RegExp.escape(Uri.encodeComponent(session.username!));
    final encPass = RegExp.escape(Uri.encodeComponent(session.password!));
    final rawUser = RegExp.escape(session.username!);
    final rawPass = RegExp.escape(session.password!);
    final escapedBase = RegExp.escape(base);
    final encPattern = RegExp('^$escapedBase/(live|movie|series)/$encUser/$encPass/');
    if (encPattern.hasMatch(url)) {
      return url.replaceFirstMapped(encPattern, (m) => 'xtream://${m.group(1)}/');
    }
    final rawPattern = RegExp('^$escapedBase/(live|movie|series)/$rawUser/$rawPass/');
    return url.replaceFirstMapped(rawPattern, (m) => 'xtream://${m.group(1)}/');
  }

  /// Extracts raw numeric series ID from `xtream://series_info/<id>` or `xt_<prefix>_series_<id>`.
  static String? extractSeriesId({String? streamUrl, String? entryId}) {
    if (streamUrl != null && streamUrl.startsWith('xtream://series_info/')) {
      final id = streamUrl.substring('xtream://series_info/'.length).trim();
      if (id.isNotEmpty) return id;
    }
    if (entryId != null) {
      final match = RegExp(r'^xt_[^_]+_series_([^_]+)$').firstMatch(entryId);
      if (match != null) return match.group(1);
    }
    return null;
  }

  /// Returns the `.m3u8` backup URL for an Xtream `.ts` live stream, or null if not applicable.
  static String? hlsBackupForLiveUrl(String resolvedUrl) {
    if (resolvedUrl.contains('/live/') && resolvedUrl.endsWith('.ts')) {
      return '${resolvedUrl.substring(0, resolvedUrl.length - 3)}.m3u8';
    }
    return null;
  }

  /// Authenticates user and returns account profile.
  Future<XtreamAccountInfo> authenticate({
    required String serverUrl,
    required String username,
    required String password,
  }) async {
    final baseUrl = normalizeUrl(serverUrl);
    final endpoint = '$baseUrl/player_api.php';

    final raw = await apiClient.get(
      endpoint,
      queryParameters: {
        'username': username,
        'password': password,
      },
    );
    final data = _decodeJsonIfNeeded(raw);

    if (data is! Map<String, dynamic>) {
      throw const BadResponseNetworkException('Invalid response format from Xtream server.');
    }

    final rawUserInfo = data['user_info'];
    if (rawUserInfo is! Map<String, dynamic>) {
      throw const UnauthorizedNetworkException('Invalid username or password.');
    }
    if (rawUserInfo['auth']?.toString() != '1') {
      throw const UnauthorizedNetworkException('Invalid username or password.');
    }

    final status = rawUserInfo['status']?.toString().trim() ?? 'Active';
    if (status.isNotEmpty && status.toLowerCase() != 'active') {
      throw UnauthorizedNetworkException('Xtream account is $status.');
    }

    final expTimestamp = rawUserInfo['exp_date']?.toString();
    DateTime? expDate;
    if (expTimestamp != null && expTimestamp.isNotEmpty && expTimestamp != 'null') {
      final seconds = int.tryParse(expTimestamp);
      if (seconds != null) {
        expDate = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
      }
    }

    return XtreamAccountInfo(
      username: username,
      status: status,
      expirationDate: expDate,
      maxConnections: int.tryParse(rawUserInfo['max_connections']?.toString() ?? '1') ?? 1,
      serverUrl: baseUrl,
    );
  }

  Future<List<Map<String, dynamic>>> _getCategories({
    required String action,
    required String serverUrl,
    required String username,
    required String password,
  }) async {
    final baseUrl = normalizeUrl(serverUrl);
    final raw = await apiClient.get(
      '$baseUrl/player_api.php',
      queryParameters: {
        'username': username,
        'password': password,
        'action': action,
      },
    );
    final data = _decodeJsonIfNeeded(raw);

    if (data is List) {
      return data.whereType<Map<String, dynamic>>().toList();
    }
    return [];
  }

  /// Fetches live TV categories.
  Future<List<Map<String, dynamic>>> getLiveCategories({
    required String serverUrl,
    required String username,
    required String password,
  }) =>
      _getCategories(
        action: 'get_live_categories',
        serverUrl: serverUrl,
        username: username,
        password: password,
      );

  /// Fetches VOD categories.
  Future<List<Map<String, dynamic>>> getVodCategories({
    required String serverUrl,
    required String username,
    required String password,
  }) =>
      _getCategories(
        action: 'get_vod_categories',
        serverUrl: serverUrl,
        username: username,
        password: password,
      );

  /// Fetches TV Series categories.
  Future<List<Map<String, dynamic>>> getSeriesCategories({
    required String serverUrl,
    required String username,
    required String password,
  }) =>
      _getCategories(
        action: 'get_series_categories',
        serverUrl: serverUrl,
        username: username,
        password: password,
      );

  Future<List<ParsedStreamItem>> _fetchBulkStreams({
    required String action,
    required StreamType type,
    required String serverUrl,
    required String username,
    required String password,
    String? categoryId,
  }) async {
    final baseUrl = normalizeUrl(serverUrl);
    final queryParams = <String, dynamic>{
      'username': username,
      'password': password,
      'action': action,
    };
    if (categoryId != null && categoryId.isNotEmpty) {
      queryParams['category_id'] = categoryId;
    }

    final data = await apiClient.get(
      '$baseUrl/player_api.php',
      queryParameters: queryParams,
      options: Options(
        receiveTimeout: const Duration(seconds: 60),
        responseType: ResponseType.plain,
      ),
    );

    final args = <String, dynamic>{
      'data': data,
      'prefix': accountPrefix(baseUrl, username),
      'typeIndex': type.index,
    };

    if (data is String) {
      return compute(_parseXtreamStreamsIsolate, args);
    }
    return _parseXtreamStreamsIsolate(args);
  }

  /// Fetches live streams, optionally filtered by category.
  Future<List<ParsedStreamItem>> getLiveStreams({
    required String serverUrl,
    required String username,
    required String password,
    String? categoryId,
  }) =>
      _fetchBulkStreams(
        action: 'get_live_streams',
        type: StreamType.live,
        serverUrl: serverUrl,
        username: username,
        password: password,
        categoryId: categoryId,
      );

  /// Fetches VOD movies.
  Future<List<ParsedStreamItem>> getVodStreams({
    required String serverUrl,
    required String username,
    required String password,
    String? categoryId,
  }) =>
      _fetchBulkStreams(
        action: 'get_vod_streams',
        type: StreamType.movie,
        serverUrl: serverUrl,
        username: username,
        password: password,
        categoryId: categoryId,
      );

  /// Fetches TV Series catalog entries.
  Future<List<ParsedStreamItem>> getSeries({
    required String serverUrl,
    required String username,
    required String password,
    String? categoryId,
  }) =>
      _fetchBulkStreams(
        action: 'get_series',
        type: StreamType.series,
        serverUrl: serverUrl,
        username: username,
        password: password,
        categoryId: categoryId,
      );

  /// Fetches seasons and episodes for an Xtream series ID.
  Future<Map<int, List<XtreamEpisode>>> getSeriesInfo({
    required String serverUrl,
    required String username,
    required String password,
    required String seriesId,
  }) async {
    final baseUrl = normalizeUrl(serverUrl);
    final raw = await apiClient.get(
      '$baseUrl/player_api.php',
      queryParameters: {
        'username': username,
        'password': password,
        'action': 'get_series_info',
        'series_id': seriesId,
      },
    );
    final data = _decodeJsonIfNeeded(raw);

    if (data is! Map<String, dynamic>) return const {};
    final rawEpisodes = data['episodes'];
    if (rawEpisodes is! Map) return const {};

    final seasons = <int, List<XtreamEpisode>>{};
    rawEpisodes.forEach((seasonKey, list) {
      if (list is! List) return;
      final seasonNum = int.tryParse(seasonKey.toString()) ?? 1;
      final parsed = <XtreamEpisode>[];
      for (final item in list) {
        if (item is! Map) continue;
        final epId = item['id']?.toString().trim() ?? '';
        if (epId.isEmpty) continue;
        final epNum = int.tryParse(item['episode_num']?.toString() ?? '') ?? (parsed.length + 1);
        final epTitle = item['title']?.toString().trim();
        final rawExt = item['container_extension']?.toString().trim() ?? '';
        parsed.add(
          XtreamEpisode(
            id: epId,
            episodeNum: epNum,
            title: (epTitle != null && epTitle.isNotEmpty) ? epTitle : 'Episode $epNum',
            containerExtension: rawExt.isEmpty ? 'mp4' : rawExt,
          ),
        );
      }
      if (parsed.isNotEmpty) {
        parsed.sort((a, b) => a.episodeNum.compareTo(b.episodeNum));
        seasons[seasonNum] = parsed;
      }
    });

    final sortedKeys = seasons.keys.toList()..sort();
    return {for (final k in sortedKeys) k: seasons[k]!};
  }
}
