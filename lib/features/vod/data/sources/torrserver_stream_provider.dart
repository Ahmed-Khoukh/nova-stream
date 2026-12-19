import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/utils/arabic_text_matcher.dart';
import '../../domain/models/stream_provider.dart';
import '../../domain/models/stream_source.dart';
import 'tmdb_service.dart';

/// Pure-Dart magnet resolver (`apibay.org` + `api.knaben.org` + `eztvx.to` + `nyaa.si`)
/// paired with a local TorrServer daemon (`http://127.0.0.1:8090`) for native `libmpv` P2P playback.
class TorrServerStreamProvider implements StreamProvider {
  static const int _minSeeders = 3;
  static const int _maxPreferredSizeBytes = 6442450944; // ~6.0 GB to include standard 1080p H.264 WEB-DL/BluRay
  static const List<String> _publicTrackers = [
    'udp://tracker.opentrackr.org:1337/announce',
    'udp://open.stealth.si:80/announce',
    'udp://tracker.torrent.eu.org:451/announce',
    'udp://tracker.dler.org:6969/announce',
    'udp://open.demonii.com:1337/announce',
    'udp://explodie.org:6969/announce',
    'udp://exodus.desync.com:6969/announce',
    'udp://tracker.bittor.pw:1337/announce',
    'udp://tracker.theoks.net:6969/announce',
    'udp://tracker-udp.gbitt.info:80/announce',
    'udp://tracker.tiny-vps.com:6969/announce',
    'udp://tracker.openbittorrent.com:6969/announce',
    'udp://tracker.moeking.me:6969/announce',
    'http://p4p.arenabg.com:1337/announce',
    'http://tracker.opentrackr.org:1337/announce',
    'http://tracker.gbitt.info:80/announce',
  ];

  static final RegExp _camRejectRegex = RegExp(
    r'\b(?:cam|hdcam|telesync|telecine|ts|tc|scr|dvdscr|workprint)\b',
    caseSensitive: false,
  );
  static final RegExp _hindiOnlyRegex = RegExp(
    r'\b(?:hindi|hindidub)\b',
    caseSensitive: false,
  );
  static final RegExp _x265Regex = RegExp(
    r'\b(?:x265|h\.?265|hevc|av1)\b',
    caseSensitive: false,
  );

  final Dio _dio;
  final TmdbService? _tmdbService;
  final String baseUrl;
  final Duration metadataPollDelay;

  @override
  String get id => 'torrserver';

  @override
  String get name => 'TorrServer P2P';

  @override
  int get priority => 2;

  TorrServerStreamProvider({
    Dio? customDio,
    TmdbService? customTmdbService,
    String? customBaseUrl,
    this.metadataPollDelay = const Duration(seconds: 1),
  })  : _dio = customDio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 4),
                receiveTimeout: const Duration(seconds: 4),
                headers: const {'Accept': 'application/json'},
              ),
            ),
        _tmdbService = customTmdbService,
        baseUrl = customBaseUrl ??
            const String.fromEnvironment(
              'TORRSERVER_URL',
              defaultValue: 'http://127.0.0.1:8090',
            );

  Future<bool> _isServerAlive(CancelToken? cancelToken) async {
    try {
      final res = await _dio
          .get(
            '$baseUrl/echo',
            cancelToken: cancelToken,
            options: Options(receiveTimeout: const Duration(milliseconds: 300)),
          )
          .timeout(const Duration(milliseconds: 300));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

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
    if (RegExp(r'[\u0600-\u06FF]').hasMatch(title)) return null;

    if (!await _isServerAlive(cancelToken)) return null;
    if (cancelToken != null && cancelToken.isCancelled) return null;

    final tmdb = _tmdbService ??
        (ServiceLocator.instance.isInitialized ? ServiceLocator.instance.tmdbService : null);
    final imdbId = await tmdb
        ?.getImdbId(tmdbId, isTv: isTv)
        .timeout(const Duration(milliseconds: 1500), onTimeout: () => null);

    final candidates = isTv
        ? await _searchTv(
            title: title,
            imdbId: imdbId,
            season: season ?? 1,
            episode: episode ?? 1,
            originalLanguage: originalLanguage,
            cancelToken: cancelToken,
          )
        : await _searchMovie(
            title: title,
            imdbId: imdbId,
            year: year,
            originalLanguage: originalLanguage,
            cancelToken: cancelToken,
          );

    if (candidates.isEmpty || (cancelToken != null && cancelToken.isCancelled)) {
      return null;
    }

    final sorted = _sortCandidates(candidates, isTv: isTv);
    StreamSource? primary;
    int winnerIndex = -1;
    final maxAttempts = sorted.length < 3 ? sorted.length : 3;
    for (int i = 0; i < maxAttempts; i++) {
      if (cancelToken != null && cancelToken.isCancelled) return null;
      final registered = await _registerWithTorrServer(
        candidate: sorted[i],
        displayTitle: title,
        isTv: isTv,
        season: season,
        episode: episode,
        cancelToken: cancelToken,
      );
      if (registered != null) {
        primary = registered;
        winnerIndex = i;
        break;
      }
    }
    if (primary == null) return null;

    final alternates = sorted
        .skip(winnerIndex + 1)
        .take(4)
        .map(
          (c) => StreamSource(
            url: _buildMagnet(c),
            serverName: _formatServerName(c),
            quality: c.quality,
            audioType: StreamAudioType.original,
          ),
        )
        .toList();
    return alternates.isEmpty ? primary : primary.copyWith(backupSources: alternates);
  }

  /// Lazily registers an alternate magnet [StreamSource] selected in-player and returns its local stream URL.
  Future<StreamSource?> activateMagnet({
    required StreamSource magnetSource,
    required String displayTitle,
    required bool isTv,
    int? season,
    int? episode,
    CancelToken? cancelToken,
  }) async {
    if (!await _isServerAlive(cancelToken)) return null;
    if (cancelToken != null && cancelToken.isCancelled) return null;

    final hashMatch = RegExp(r'btih:([a-fA-F0-9]{40})').firstMatch(magnetSource.url);
    final hash = hashMatch?.group(1) ?? '';
    if (hash.isEmpty) return null;

    final cand = _TorrentCandidate(
      hash: hash,
      name: magnetSource.serverName,
      seeders: 0,
      sizeBytes: 0,
      quality: magnetSource.quality,
      imdb: '',
      magnetUrl: magnetSource.url,
      isPack: magnetSource.serverName.contains('Pack'),
    );
    final resolved = await _registerWithTorrServer(
      candidate: cand,
      displayTitle: displayTitle,
      isTv: isTv,
      season: season,
      episode: episode,
      cancelToken: cancelToken,
    );
    return resolved?.copyWith(serverName: magnetSource.serverName);
  }

  Future<List<_TorrentCandidate>> _searchMovie({
    required String title,
    String? imdbId,
    int? year,
    String? originalLanguage,
    CancelToken? cancelToken,
  }) async {
    final q = year != null ? '$title $year' : title;
    final futures = await Future.wait([
      _queryApiBay(q, cancelToken: cancelToken),
      _queryKnaben(
        q,
        categoryId: 3000000,
        originalLanguage: originalLanguage,
        cancelToken: cancelToken,
      ),
      if (originalLanguage?.toLowerCase() == 'ja')
        _queryNyaa(
          title: title,
          isTv: false,
          year: year,
          originalLanguage: originalLanguage,
          cancelToken: cancelToken,
        )
      else
        Future.value(<_TorrentCandidate>[]),
    ]);

    final items = futures[0] as List<Map<String, dynamic>>;
    final knabenResults = futures[1] as List<_TorrentCandidate>;
    final nyaaResults = futures[2] as List<_TorrentCandidate>;
    final results = <_TorrentCandidate>[
      ...knabenResults.where((c) => _matchesTitleTokens(c.name, title, year: year)),
      ...nyaaResults,
    ];

    for (final item in items) {
      final cand = _parseApiBayItem(
        item,
        originalLanguage: originalLanguage,
      );
      if (cand == null) continue;

      if (imdbId != null && imdbId.isNotEmpty) {
        if (cand.imdb.isNotEmpty) {
          if (cand.imdb.toLowerCase() != imdbId.toLowerCase()) continue;
        } else if (!_matchesTitleTokens(cand.name, title, year: year)) {
          continue;
        }
      } else if (!_matchesTitleTokens(cand.name, title, year: year)) {
        continue;
      }
      results.add(cand);
    }
    return results;
  }

  Future<List<_TorrentCandidate>> _searchTv({
    required String title,
    String? imdbId,
    required int season,
    required int episode,
    String? originalLanguage,
    CancelToken? cancelToken,
  }) async {
    final sStr = season.toString().padLeft(2, '0');
    final eStr = episode.toString().padLeft(2, '0');
    final epTag = 'S${sStr}E$eStr';
    final isAnime = originalLanguage?.toLowerCase() == 'ja';

    final futures = await Future.wait([
      if (imdbId != null && imdbId.startsWith('tt'))
        _queryEztv(imdbId.substring(2), season: season, episode: episode, originalLanguage: originalLanguage, cancelToken: cancelToken)
      else
        Future.value(<_TorrentCandidate>[]),
      _queryApiBay('$title $epTag', cancelToken: cancelToken).then(
        (items) => items
            .map((i) => _parseApiBayItem(i, originalLanguage: originalLanguage))
            .whereType<_TorrentCandidate>()
            .where((c) => matchesExactSeasonEpisode(c.name, season, episode) && _matchesTitleTokens(c.name, title))
            .toList(),
      ),
      _queryKnaben(
        '$title $epTag',
        categoryId: 2000000,
        originalLanguage: originalLanguage,
        cancelToken: cancelToken,
      ).then(
        (items) => items
            .where((c) => matchesExactSeasonEpisode(c.name, season, episode) && _matchesTitleTokens(c.name, title))
            .toList(),
      ),
      if (isAnime)
        _queryNyaa(
          title: title,
          isTv: true,
          season: season,
          episode: episode,
          originalLanguage: originalLanguage,
          cancelToken: cancelToken,
        )
      else
        Future.value(<_TorrentCandidate>[]),
    ]);

    final combined = <_TorrentCandidate>[...futures[0], ...futures[1], ...futures[2], ...futures[3]];
    if (combined.any((c) => c.seeders >= 10) || (cancelToken != null && cancelToken.isCancelled)) {
      return combined;
    }

    // Fallback to single-season packs when no healthy (>= 10 seeds) individual-episode torrent exists.
    final packFutures = await Future.wait([
      _queryApiBay('$title S$sStr', cancelToken: cancelToken).then(
        (items) => items
            .map((i) => _parseApiBayItem(i, originalLanguage: originalLanguage, isPack: true))
            .whereType<_TorrentCandidate>()
            .toList(),
      ),
      _queryKnaben(
        '$title S$sStr',
        categoryId: 2000000,
        originalLanguage: originalLanguage,
        isPack: true,
        cancelToken: cancelToken,
      ),
    ]);
    final packs = [...packFutures[0], ...packFutures[1]]
        .where((c) => _matchesTitleTokens(c.name, title) && isMatchingSeasonPack(c.name, season));
    return [...combined, ...packs];
  }

  Future<List<Map<String, dynamic>>> _queryApiBay(
    String query, {
    CancelToken? cancelToken,
  }) async {
    try {
      final res = await _dio.get(
        'https://apibay.org/q.php',
        queryParameters: {'q': query, 'cat': '200'},
        cancelToken: cancelToken,
      );
      if (res.data is List) {
        return (res.data as List).whereType<Map<String, dynamic>>().toList();
      }
    } catch (e) {
      debugPrint('[TorrServerProvider] APIBay error: $e');
    }
    return [];
  }

  Future<List<_TorrentCandidate>> _queryKnaben(
    String query, {
    required int categoryId,
    String? originalLanguage,
    bool isPack = false,
    CancelToken? cancelToken,
  }) async {
    try {
      final res = await _dio.post(
        'https://api.knaben.org/v1',
        data: {
          'query': query,
          'size': 20,
          'order_by': 'seeders',
          'order_direction': 'desc',
          'categories': [categoryId],
        },
        cancelToken: cancelToken,
        options: Options(receiveTimeout: const Duration(seconds: 4)),
      );
      final body = _asJsonMap(res.data);
      final hits = body?['hits'] as List<dynamic>?;
      if (hits == null) return [];

      final out = <_TorrentCandidate>[];
      for (final raw in hits) {
        if (raw is! Map) continue;
        final hit = Map<String, dynamic>.from(raw);
        final name = (hit['title']?.toString() ?? '').trim();
        final rawMagnet = hit['magnetUrl']?.toString().trim();
        final magnetUrl = (rawMagnet != null && rawMagnet.isNotEmpty) ? rawMagnet : null;
        var hash = (hit['hash']?.toString() ?? '').trim();
        if (hash.isEmpty && magnetUrl != null) {
          hash = RegExp(r'btih:([a-fA-F0-9]{40})').firstMatch(magnetUrl)?.group(1) ?? '';
        }
        final rawSeeds = hit['liveSeeders'] ?? hit['seeders'];
        final seeders = int.tryParse(rawSeeds?.toString() ?? '') ?? 0;
        final sizeBytes = int.tryParse(hit['bytes']?.toString() ?? '') ?? 0;

        if (!_isAcceptableRelease(
          hash: hash,
          name: name,
          seeders: seeders,
          originalLanguage: originalLanguage,
        )) {
          continue;
        }
        out.add(_TorrentCandidate(
          hash: hash,
          name: name,
          seeders: seeders,
          sizeBytes: sizeBytes,
          quality: _detectQuality(name),
          imdb: '',
          magnetUrl: magnetUrl,
          isPack: isPack,
        ));
      }
      return out;
    } catch (e) {
      debugPrint('[TorrServerProvider] Knaben error: $e');
      return [];
    }
  }

  Future<List<_TorrentCandidate>> _queryEztv(
    String numericImdb, {
    required int season,
    required int episode,
    String? originalLanguage,
    CancelToken? cancelToken,
  }) async {
    try {
      final res = await _dio.get(
        'https://eztvx.to/api/get-torrents',
        queryParameters: {'imdb_id': numericImdb, 'limit': 100},
        cancelToken: cancelToken,
      );
      if (res.data is! Map<String, dynamic>) return [];
      final torrents = res.data['torrents'] as List<dynamic>?;
      if (torrents == null) return [];

      final out = <_TorrentCandidate>[];
      for (final raw in torrents) {
        if (raw is! Map<String, dynamic>) continue;
        final sNum = int.tryParse(raw['season']?.toString() ?? '');
        final eNum = int.tryParse(raw['episode']?.toString() ?? '');
        if (sNum != season || eNum != episode) continue;

        final hash = (raw['hash']?.toString() ?? '').trim();
        final name = (raw['title'] ?? raw['filename'] ?? '').toString().trim();
        final seeders = int.tryParse(raw['seeds']?.toString() ?? '') ?? 0;
        final sizeBytes = int.tryParse(raw['size_bytes']?.toString() ?? '') ?? 0;

        if (!_isAcceptableRelease(
          hash: hash,
          name: name,
          seeders: seeders,
          originalLanguage: originalLanguage,
        )) {
          continue;
        }
        out.add(_TorrentCandidate(
          hash: hash,
          name: name,
          seeders: seeders,
          sizeBytes: sizeBytes,
          quality: _detectQuality(name),
          imdb: 'tt$numericImdb',
          magnetUrl: raw['magnet_url']?.toString(),
        ));
      }
      return out;
    } catch (e) {
      debugPrint('[TorrServerProvider] EZTV error: $e');
      return [];
    }
  }

  Future<List<_TorrentCandidate>> _queryNyaa({
    required String title,
    required bool isTv,
    int? season,
    int? episode,
    int? year,
    String? originalLanguage,
    CancelToken? cancelToken,
  }) async {
    try {
      final query = isTv ? title : (year != null ? '$title $year' : title);
      final res = await _dio.get<String>(
        'https://nyaa.si/',
        queryParameters: {
          'page': 'rss',
          'q': query,
          'c': '1_2',
          'f': '0',
          's': 'seeders',
          'o': 'desc',
        },
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.plain,
          receiveTimeout: const Duration(seconds: 4),
        ),
      );
      final xml = res.data;
      if (xml == null || xml.isEmpty) return [];

      final itemRegex = RegExp(r'<item>([\s\S]*?)</item>', caseSensitive: false);
      final titleRegex = RegExp(r'<title>([\s\S]*?)</title>', caseSensitive: false);
      final hashRegex = RegExp(r'<nyaa:infoHash>([a-fA-F0-9]{40})</nyaa:infoHash>', caseSensitive: false);
      final seedsRegex = RegExp(r'<nyaa:seeders>(\d+)</nyaa:seeders>', caseSensitive: false);
      final sizeRegex = RegExp(r'<nyaa:size>([^<]+)</nyaa:size>', caseSensitive: false);

      final out = <_TorrentCandidate>[];
      for (final match in itemRegex.allMatches(xml)) {
        final block = match.group(1)!;
        final rawTitle = titleRegex.firstMatch(block)?.group(1)?.trim() ?? '';
        final itemTitle = _decodeXmlEntities(rawTitle);
        final hash = hashRegex.firstMatch(block)?.group(1)?.trim() ?? '';
        final seeders = int.tryParse(seedsRegex.firstMatch(block)?.group(1) ?? '') ?? 0;
        final sizeBytes = _parseHumanSizeToBytes(sizeRegex.firstMatch(block)?.group(1) ?? '');

        if (!_isAcceptableRelease(
          hash: hash,
          name: itemTitle,
          seeders: seeders,
          originalLanguage: originalLanguage,
        )) {
          continue;
        }
        if (!_matchesTitleTokens(itemTitle, title, year: isTv ? null : year)) {
          continue;
        }

        var isPack = false;
        if (isTv && season != null && episode != null) {
          if (hasConflictingSeason(itemTitle, season)) continue;
          if (season > 1 && !hasExplicitSeason(itemTitle, season)) continue;

          final matchesEp = matchesExactSeasonEpisode(itemTitle, season, episode);
          final hasBatchRange = RegExp(r'(?<!\d)\d{1,3}\s*[-~]\s*\d{2,3}(?!\d)').hasMatch(itemTitle) ||
              RegExp(r'\b(?:batch|complete)\b', caseSensitive: false).hasMatch(itemTitle);
          final animeDashEp = !hasBatchRange &&
              RegExp('(?:^|[\\s._\\-\\[\\(])-\\s*0?$episode(?:v\\d)?(?=[\\s._\\]\\)\\[]|\$)', caseSensitive: false)
                  .hasMatch(itemTitle);

          if (matchesEp || animeDashEp) {
            isPack = false;
          } else if (isMatchingSeasonPack(itemTitle, season)) {
            isPack = true;
          } else {
            continue;
          }
        }

        out.add(_TorrentCandidate(
          hash: hash,
          name: itemTitle,
          seeders: seeders,
          sizeBytes: sizeBytes,
          quality: _detectQuality(itemTitle),
          imdb: '',
          isPack: isPack,
        ));
      }
      return out;
    } catch (e) {
      debugPrint('[TorrServerProvider] Nyaa error: $e');
      return [];
    }
  }

  static String _decodeXmlEntities(String input) {
    return input
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&#039;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }

  static int _parseHumanSizeToBytes(String raw) {
    final m = RegExp(r'([\d.]+)\s*(GiB|MiB|KiB|GB|MB|KB)', caseSensitive: false).firstMatch(raw);
    if (m == null) return 0;
    final val = double.tryParse(m.group(1)!) ?? 0;
    switch (m.group(2)!.toUpperCase()) {
      case 'GIB':
        return (val * 1073741824).round();
      case 'MIB':
        return (val * 1048576).round();
      case 'KIB':
        return (val * 1024).round();
      case 'GB':
        return (val * 1000000000).round();
      case 'MB':
        return (val * 1000000).round();
      case 'KB':
        return (val * 1000).round();
      default:
        return 0;
    }
  }

  _TorrentCandidate? _parseApiBayItem(
    Map<String, dynamic> item, {
    String? originalLanguage,
    bool isPack = false,
  }) {
    final hash = (item['info_hash']?.toString() ?? '').trim();
    final name = (item['name']?.toString() ?? '').trim();
    final seeders = int.tryParse(item['seeders']?.toString() ?? '') ?? 0;
    final sizeBytes = int.tryParse(item['size']?.toString() ?? '') ?? 0;
    final imdb = (item['imdb']?.toString() ?? '').trim();

    if (!_isAcceptableRelease(
      hash: hash,
      name: name,
      seeders: seeders,
      originalLanguage: originalLanguage,
    )) {
      return null;
    }

    return _TorrentCandidate(
      hash: hash,
      name: name,
      seeders: seeders,
      sizeBytes: sizeBytes,
      quality: _detectQuality(name),
      imdb: imdb,
      isPack: isPack,
    );
  }

  bool _isAcceptableRelease({
    required String hash,
    required String name,
    required int seeders,
    String? originalLanguage,
  }) {
    if (hash.length != 40 || hash == '0000000000000000000000000000000000000000') {
      return false;
    }
    if (name.isEmpty || seeders < _minSeeders) return false;
    if (_camRejectRegex.hasMatch(name)) return false;
    if (originalLanguage?.toLowerCase() != 'hi' && _hindiOnlyRegex.hasMatch(name)) {
      return false;
    }
    return true;
  }

  bool _matchesTitleTokens(String candidateName, String queryTitle, {int? year}) {
    if (year != null) {
      final yearMatch = RegExp(r'\b(19\d{2}|20\d{2})\b').firstMatch(candidateName);
      if (yearMatch != null) {
        final candYear = int.tryParse(yearMatch.group(1)!);
        if (candYear != null && (candYear - year).abs() > 1) return false;
      }
    }
    final qTokens = ArabicTextMatcher.tokenize(queryTitle).toSet();
    if (qTokens.isEmpty) return false;
    final cTokens = ArabicTextMatcher.tokenize(candidateName).toSet();
    final matched = qTokens.where(cTokens.contains).length;
    return matched / qTokens.length >= 0.8;
  }

  String _detectQuality(String name) {
    final lower = name.toLowerCase();
    if (lower.contains('2160') || lower.contains('4k')) return '4K';
    if (lower.contains('1080')) return '1080p';
    if (lower.contains('720')) return '720p';
    return '720p';
  }

  @visibleForTesting
  static bool matchesExactSeasonEpisode(String text, int season, int episode) {
    final sPattern = RegExp('(?<![a-z0-9])s0?$season[\\s._-]*e0?$episode(?!\\d)', caseSensitive: false);
    final xPattern = RegExp('(?<!\\d)${season}x0?$episode(?!\\d)', caseSensitive: false);
    return sPattern.hasMatch(text) || xPattern.hasMatch(text);
  }

  static Iterable<int> _extractMentionedSeasons(String text) sync* {
    for (final m in RegExp(r'(?<![a-z0-9])s(\d{1,2})(?=e\d|[^a-z0-9]|$)', caseSensitive: false).allMatches(text)) {
      final n = int.tryParse(m.group(1)!);
      if (n != null) yield n;
    }
    for (final m in RegExp(r'\bseason[\s._-]*(\d{1,2})(?!\d)', caseSensitive: false).allMatches(text)) {
      final n = int.tryParse(m.group(1)!);
      if (n != null) yield n;
    }
    for (final m in RegExp(r'(?<![a-z0-9])(\d{1,2})(?:st|nd|rd|th)[\s._-]+season\b', caseSensitive: false).allMatches(text)) {
      final n = int.tryParse(m.group(1)!);
      if (n != null) yield n;
    }
  }

  @visibleForTesting
  static bool hasExplicitSeason(String text, int targetSeason) {
    return _extractMentionedSeasons(text).any((s) => s == targetSeason);
  }

  @visibleForTesting
  static bool hasConflictingSeason(String text, int targetSeason) {
    return _extractMentionedSeasons(text).any((s) => s != targetSeason);
  }

  @visibleForTesting
  static bool isMatchingSeasonPack(String text, int season) {
    if (RegExp(r'(?<![a-z0-9])s\d{1,2}[\s._-]*e\d{1,3}(?!\d)', caseSensitive: false).hasMatch(text)) {
      return false;
    }
    if (hasConflictingSeason(text, season)) return false;
    if (hasExplicitSeason(text, season)) return true;
    return season == 1 &&
        (RegExp(r'\b(?:batch|complete)\b', caseSensitive: false).hasMatch(text) ||
            RegExp(r'(?<!\d)0?1\s*[-~]\s*\d{2,3}(?!\d)').hasMatch(text));
  }

  static String _formatSize(int bytes) {
    if (bytes <= 0) return '';
    if (bytes >= 1073741824) {
      return '${(bytes / 1073741824).toStringAsFixed(1)} GB';
    }
    return '${(bytes / 1048576).round()} MB';
  }

  static String _formatServerName(_TorrentCandidate c) {
    final size = _formatSize(c.sizeBytes);
    final sizePart = size.isNotEmpty ? ' • $size' : '';
    final packPart = c.isPack ? ' • Pack' : '';
    return 'TorrServer (${c.quality}$sizePart • ${c.seeders} seeds$packPart)';
  }

  bool _isHeavyForLowSeeds(_TorrentCandidate c, {required bool isTv}) {
    if (c.seeders >= 10 || c.sizeBytes <= 0) return false;
    if (c.isPack) return c.sizeBytes > 26843545600; // 25 GB
    if (isTv) return c.sizeBytes > 1288490188; // 1.2 GB
    return c.sizeBytes > 3758096384; // 3.5 GB
  }

  List<_TorrentCandidate> _sortCandidates(
    List<_TorrentCandidate> candidates, {
    required bool isTv,
  }) {
    final deduped = <String, _TorrentCandidate>{};
    for (final c in candidates) {
      final key = c.hash.toLowerCase();
      final existing = deduped[key];
      if (existing == null ||
          c.seeders > existing.seeders ||
          (c.seeders == existing.seeders &&
              (existing.magnetUrl == null || existing.magnetUrl!.isEmpty) &&
              c.magnetUrl != null &&
              c.magnetUrl!.isNotEmpty)) {
        deduped[key] = c;
      }
    }
    final unique = deduped.values.toList();
    final preferred = unique
        .where((c) => c.isPack || c.sizeBytes == 0 || c.sizeBytes <= _maxPreferredSizeBytes)
        .toList();
    final pool = preferred.isNotEmpty ? preferred : unique;
    final maxSeeds = pool.fold<int>(0, (m, c) => c.seeders > m ? c.seeders : m);
    final prefer720pForLowSeeds = maxSeeds < 25;

    final hasHealthyPack = pool.any((c) => c.isPack && c.seeders >= 10);
    int packHealthBucket(_TorrentCandidate c) {
      if (!c.isPack && (c.seeders >= 10 || !hasHealthyPack)) return 2;
      if (c.isPack && c.seeders >= 10) return 1;
      return 0;
    }

    pool.sort((a, b) {
      final aHd = (a.quality == '1080p' || a.quality == '720p') ? 1 : 0;
      final bHd = (b.quality == '1080p' || b.quality == '720p') ? 1 : 0;
      if (bHd != aHd) return bHd.compareTo(aHd);
      final aHeavy = _isHeavyForLowSeeds(a, isTv: isTv);
      final bHeavy = _isHeavyForLowSeeds(b, isTv: isTv);
      if (aHeavy != bHeavy) return aHeavy ? 1 : -1;
      final bucketCmp = packHealthBucket(b).compareTo(packHealthBucket(a));
      if (bucketCmp != 0) return bucketCmp;
      if (prefer720pForLowSeeds) {
        final a720 = a.quality == '720p' ? 1 : 0;
        final b720 = b.quality == '720p' ? 1 : 0;
        if (b720 != a720) return b720.compareTo(a720);
      }
      final aFastSeek = (a.seeders >= 50 && !_x265Regex.hasMatch(a.name)) ? 1 : 0;
      final bFastSeek = (b.seeders >= 50 && !_x265Regex.hasMatch(b.name)) ? 1 : 0;
      if (bFastSeek != aFastSeek) return bFastSeek.compareTo(aFastSeek);
      return b.seeders.compareTo(a.seeders);
    });
    return pool;
  }

  String _buildMagnet(_TorrentCandidate c) {
    final existing = c.magnetUrl;
    if (existing != null && existing.startsWith('magnet:')) {
      final lowerExisting = existing.toLowerCase();
      final missingTrackers = StringBuffer();
      for (final tracker in _publicTrackers) {
        final encoded = Uri.encodeComponent(tracker);
        if (!lowerExisting.contains(tracker.toLowerCase()) &&
            !lowerExisting.contains(encoded.toLowerCase())) {
          missingTrackers.write('&tr=$encoded');
        }
      }
      return '$existing$missingTrackers';
    }
    final trackers = _publicTrackers.map((t) => '&tr=${Uri.encodeComponent(t)}').join();
    return 'magnet:?xt=urn:btih:${c.hash}&dn=${Uri.encodeComponent(c.name)}$trackers';
  }

  Future<StreamSource?> _registerWithTorrServer({
    required _TorrentCandidate candidate,
    required String displayTitle,
    required bool isTv,
    int? season,
    int? episode,
    CancelToken? cancelToken,
  }) async {
    var activeHash = candidate.hash;
    try {
      final magnet = _buildMagnet(candidate);
      final res = await _dio
          .post(
            '$baseUrl/torrents',
            data: {
              'action': 'add',
              'link': magnet,
              'title': displayTitle,
              'save_to_db': false,
            },
            cancelToken: cancelToken,
          )
          .timeout(const Duration(seconds: 3));

      int fileIndex = 1;
      List<dynamic>? stats;
      if (res.data is Map<String, dynamic>) {
        final returnedHash = res.data['hash']?.toString().trim();
        if (returnedHash != null && returnedHash.isNotEmpty) {
          activeHash = returnedHash;
        }
        stats = res.data['file_stats'] as List<dynamic>?;
      }

      Future<StreamSource?> abortAndCleanup() async {
        await removeTorrent(activeHash);
        return null;
      }

      if (stats != null && stats.isNotEmpty) {
        final resolvedIndex = pickVideoFileId(stats, isTv: isTv, season: season, episode: episode);
        if (resolvedIndex == null) {
          debugPrint('[TorrServerProvider] Aborting ${candidate.name}: exact episode S${season}E$episode not found in file_stats.');
          return await abortAndCleanup();
        }
        fileIndex = resolvedIndex;
        if (cancelToken != null && cancelToken.isCancelled) return await abortAndCleanup();
        await _preloadIndex(activeHash, fileIndex, cancelToken, const Duration(seconds: 3));
      } else {
        // Magnet add returns before GotInfo(); preload index=1 briefly to trigger metadata download.
        await _preloadIndex(activeHash, 1, cancelToken, const Duration(seconds: 3));
        if (cancelToken != null && cancelToken.isCancelled) return await abortAndCleanup();

        try {
          final statRes = await _dio
              .get(
                '$baseUrl/stream',
                queryParameters: {'link': activeHash, 'stat': ''},
                cancelToken: cancelToken,
                options: Options(receiveTimeout: const Duration(seconds: 2)),
              )
              .timeout(const Duration(seconds: 2));
          final statFiles = _asJsonMap(statRes.data)?['file_stats'] as List<dynamic>?;
          if (statFiles != null && statFiles.isNotEmpty) {
            stats = statFiles;
          }
        } catch (_) {
          // &stat lookup failed or timed out; fall back to action=get below.
        }

        if (stats == null || stats.isEmpty) {
          for (var attempt = 0; attempt < 2; attempt++) {
            if (cancelToken != null && cancelToken.isCancelled) return await abortAndCleanup();
            if (metadataPollDelay > Duration.zero) {
              await Future<void>.delayed(metadataPollDelay);
            }
            if (cancelToken != null && cancelToken.isCancelled) return await abortAndCleanup();
            try {
              final getRes = await _dio
                  .post(
                    '$baseUrl/torrents',
                    data: {'action': 'get', 'hash': activeHash},
                    cancelToken: cancelToken,
                  )
                  .timeout(const Duration(milliseconds: 1500));
              final fetchedStats = _asJsonMap(getRes.data)?['file_stats'] as List<dynamic>?;
              if (fetchedStats != null && fetchedStats.isNotEmpty) {
                stats = fetchedStats;
                break;
              }
            } catch (_) {
              // Fallback action=get failed or timed out; continue trying.
            }
          }
        }

        if (stats != null && stats.isNotEmpty) {
          final resolvedIndex = pickVideoFileId(stats, isTv: isTv, season: season, episode: episode);
          if (resolvedIndex == null) {
            debugPrint('[TorrServerProvider] Aborting ${candidate.name}: exact episode S${season}E$episode not found in file_stats.');
            return await abortAndCleanup();
          }
          fileIndex = resolvedIndex;
        } else if (candidate.isPack) {
          debugPrint('[TorrServerProvider] Aborting ${candidate.name}: season pack file_stats unavailable.');
          return await abortAndCleanup();
        }
        if (fileIndex != 1 && (cancelToken == null || !cancelToken.isCancelled)) {
          await _preloadIndex(activeHash, fileIndex, cancelToken, const Duration(seconds: 2));
        }
      }
      if (cancelToken != null && cancelToken.isCancelled) return await abortAndCleanup();

      final streamUrl =
          '$baseUrl/stream?link=${Uri.encodeComponent(activeHash)}&index=$fileIndex&play';
      debugPrint(
        '[TorrServerProvider] Registered ${candidate.name} (${candidate.seeders} seeds, index=$fileIndex/${stats?.length ?? 0}) -> $streamUrl',
      );
      return StreamSource(
        url: streamUrl,
        serverName: _formatServerName(candidate),
        quality: candidate.quality,
        audioType: StreamAudioType.original,
      );
    } catch (e) {
      if (cancelToken != null && cancelToken.isCancelled) {
        unawaited(removeTorrent(activeHash));
      }
      debugPrint('[TorrServerProvider] Registration failed: $e');
      return null;
    }
  }

  Future<void> _preloadIndex(
    String activeHash,
    int fileIndex,
    CancelToken? cancelToken,
    Duration timeout,
  ) async {
    try {
      await _dio
          .get(
            '$baseUrl/stream',
            queryParameters: {'link': activeHash, 'index': fileIndex, 'preload': ''},
            cancelToken: cancelToken,
            options: Options(receiveTimeout: timeout),
          )
          .timeout(timeout);
    } catch (_) {
      // Preload timeout is non-fatal; libmpv will retry/attach as peers connect.
    }
  }

  Future<void> removeTorrent(String activeHash) async {
    try {
      await _dio
          .post(
            '$baseUrl/torrents',
            data: {'action': 'rem', 'hash': activeHash},
          )
          .timeout(const Duration(seconds: 1));
    } catch (_) {}
  }

  Map<String, dynamic>? _asJsonMap(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is String && data.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(data);
        if (decoded is Map<String, dynamic>) return decoded;
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return null;
  }

  @visibleForTesting
  static int? pickVideoFileId(
    List<dynamic> fileStats, {
    required bool isTv,
    int? season,
    int? episode,
  }) {
    final videos = <({int id, String path, int length})>[];
    for (final raw in fileStats) {
      if (raw is! Map) continue;
      final rawPath = raw['path']?.toString() ?? '';
      final lower = rawPath.toLowerCase();
      if (lower.contains('sample')) continue;
      final isVideo = lower.endsWith('.mkv') ||
          lower.endsWith('.mp4') ||
          lower.endsWith('.avi') ||
          lower.endsWith('.webm');
      if (!isVideo) continue;
      final idVal = int.tryParse(raw['id']?.toString() ?? '');
      if (idVal == null) continue;
      final len = int.tryParse(raw['length']?.toString() ?? '') ?? 0;
      videos.add((id: idVal, path: rawPath, length: len));
    }
    if (videos.isEmpty) return null;

    if (!isTv || season == null || episode == null) {
      videos.sort((a, b) => b.length.compareTo(a.length));
      return videos.first.id;
    }

    if (videos.length == 1) {
      final only = videos.first;
      final seMatch = RegExp(r'(?<![a-z0-9])s(\d{1,2})[\s._-]*e(\d{1,3})(?!\d)', caseSensitive: false)
          .firstMatch(only.path);
      if (seMatch != null) {
        final sNum = int.tryParse(seMatch.group(1)!);
        final eNum = int.tryParse(seMatch.group(2)!);
        if (sNum != season || eNum != episode) return null;
      }
      if (hasConflictingSeason(only.path, season)) return null;
      return only.id;
    }

    final exactSe = videos.where((v) => matchesExactSeasonEpisode(v.path, season, episode)).toList();
    if (exactSe.isNotEmpty) {
      exactSe.sort((a, b) => b.length.compareTo(a.length));
      return exactSe.first.id;
    }

    final epPattern = RegExp(
      '(?:(?<![a-z0-9])(?:ep?\\.?[\\s._-]*|episode[\\s._-]*)0?$episode(?!\\d)|(?:^|[\\s._\\-\\[\\(])-\\s*0?$episode(?:v\\d)?(?=[\\s._\\]\\)\\[]|\$))',
      caseSensitive: false,
    );
    final epOnly = videos
        .where((v) => !hasConflictingSeason(v.path, season) && epPattern.hasMatch(v.path))
        .toList();
    if (epOnly.isNotEmpty) {
      epOnly.sort((a, b) => b.length.compareTo(a.length));
      return epOnly.first.id;
    }

    return null;
  }
}

class _TorrentCandidate {
  final String hash;
  final String name;
  final int seeders;
  final int sizeBytes;
  final String quality;
  final String imdb;
  final String? magnetUrl;
  final bool isPack;

  const _TorrentCandidate({
    required this.hash,
    required this.name,
    required this.seeders,
    required this.sizeBytes,
    required this.quality,
    required this.imdb,
    this.magnetUrl,
    this.isPack = false,
  });
}
