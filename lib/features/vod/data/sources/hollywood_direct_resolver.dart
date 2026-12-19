import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../../../../core/di/service_locator.dart';
import '../../domain/models/stream_provider.dart';
import '../../domain/models/stream_source.dart';
import 'media_verifier.dart';
import 'tmdb_service.dart';

/// Pure-Dart high-speed direct stream resolver for Hollywood movies and Western TV series.
/// Communicates directly with global CDN clusters with dynamic HMAC-MD5 request signing.
class HollywoodDirectResolver implements StreamProvider {
  final Dio _dio;
  final String baseUrl;
  final String deviceId;
  final TmdbService? _tmdbService;

  @override
  String get id => 'hollywood_direct';

  @override
  String get name => 'Hollywood Direct CDN';

  @override
  int get priority => 0; // Highest priority for instant zero-buffering native playback

  // shortcut: dev fallback key in source; pass --dart-define-from-file and remove defaultValue before public release.
  static const String _gatewaySecret = String.fromEnvironment(
    'MOVIEBOX_GATEWAY_SECRET',
    defaultValue: '76iRl07s0xSN9jqmEWAt79EBJZulIQIsV64FZr2O',
  );
  static const String _appId = String.fromEnvironment(
    'MOVIEBOX_APP_ID',
    defaultValue: '4U01pxRu278GqCZKY9',
  );
  static const String _appVersion = '4.0.02';
  static const String _userAgent = 'MovieBox/4.0.02 (Android 14; Pixel 6)';

  String? _sessionToken;
  DateTime? _tokenExpiry;

  HollywoodDirectResolver({
    Dio? customDio,
    String? customBaseUrl,
    String? customDeviceId,
    TmdbService? customTmdbService,
  })  : _dio = customDio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 7),
                receiveTimeout: const Duration(seconds: 7),
              ),
            ),
        baseUrl = customBaseUrl ?? 'https://apig.inmoviebox.com',
        deviceId = customDeviceId ??
            ('86820305${1000000 + Random().nextInt(8999999)}'),
        _tmdbService = customTmdbService;

  /// Generates the dynamic client token: `<timestamp>,<md5(reversed_timestamp)>`.
  String _generateClientToken(int timestamp) {
    final reversed = timestamp.toString().split('').reversed.join('');
    final hash = md5.convert(utf8.encode(reversed)).toString();
    return '$timestamp,$hash';
  }

  /// Generates the cryptographic x-tr-signature required by the CDN gateway.
  String _generateTrSignature({
    required String method,
    required String path,
    required int timestamp,
    Map<String, String>? queryParams,
    String body = '',
  }) {
    String canonicalResource = path;
    if (queryParams != null && queryParams.isNotEmpty) {
      final sortedKeys = queryParams.keys.toList()..sort();
      final sortedQuery = sortedKeys
          .map((k) => '$k=${queryParams[k]}')
          .join('&');
      canonicalResource = '$path?$sortedQuery';
    }

    String bodyHash = '';
    String bodyLength = '';
    if (body.isNotEmpty) {
      final bodyBytes = utf8.encode(body);
      bodyLength = bodyBytes.length.toString();
      bodyHash = md5.convert(bodyBytes).toString();
    }

    final canonical = [
      method.toUpperCase(),
      'application/json',
      'application/json;charset=UTF-8',
      bodyLength,
      timestamp.toString(),
      bodyHash,
      canonicalResource,
    ].join('\n');

    final keyBytes = base64.decode(_gatewaySecret);
    final hmacSha = Hmac(md5, keyBytes);
    final digest = hmacSha.convert(utf8.encode(canonical));
    final sigB64 = base64.encode(digest.bytes);

    return '$timestamp|2|$sigB64';
  }

  /// Builds client info metadata payload for authentication.
  String _getClientInfoJson() {
    return json.encode({
      'package_name': 'com.community.oneroom',
      'version_name': _appVersion,
      'version_code': 50020126,
      'os': 'android',
      'os_version': '14',
      'install_ch': 'ps',
      'device_id': deviceId,
      'install_store': 'ps',
      'gaid': '',
      'brand': 'Google',
      'model': 'Pixel 6',
      'system_language': 'en',
      'net': 'wifi',
      'region': 'IN',
      'timezone': 'America/New_York',
      'sp_code': '404',
    });
  }

  Map<String, String> _signedHeaders({
    required int timestamp,
    required String signature,
    String? token,
  }) {
    return {
      'User-Agent': _userAgent,
      'Accept': 'application/json',
      'Content-Type': 'application/json;charset=UTF-8',
      'X-M-Version': _appVersion,
      'X-Sign-Version': '2.0',
      'X-Timestamp': timestamp.toString(),
      'X-Client-Token': _generateClientToken(timestamp),
      'x-tr-signature': signature,
      'X-Client-Info': _getClientInfoJson(),
      if (token != null) 'Authorization': 'Bearer $token',
      'appid': _appId,
      'os': 'android',
      'lang': 'en',
      'region': 'IN',
    };
  }

  /// Ensures an active guest token exists or performs visitor login to fetch one.
  Future<String?> _ensureToken({CancelToken? cancelToken}) async {
    if (_sessionToken != null &&
        _tokenExpiry != null &&
        DateTime.now().isBefore(_tokenExpiry!)) {
      return _sessionToken;
    }

    try {
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final path = '/wefeed-mobile-bff/user-api/visitor-login';
      final body = json.encode({
        'device_id': deviceId,
        'deviceId': deviceId,
        'package_name': 'com.community.oneroom',
      });

      final signature = _generateTrSignature(
        method: 'POST',
        path: path,
        timestamp: timestamp,
        body: body,
      );

      final response = await _dio.post(
        '$baseUrl$path',
        data: body,
        cancelToken: cancelToken,
        options: Options(headers: _signedHeaders(timestamp: timestamp, signature: signature)),
      );

      if (response.data is Map<String, dynamic>) {
        final data = response.data['data'] as Map<String, dynamic>?;
        final token = data?['token'] as String?;
        if (token != null && token.isNotEmpty) {
          _sessionToken = token;
          _tokenExpiry = DateTime.now().add(const Duration(days: 14));
          return token;
        }
      }
    } catch (e) {
      if (e is DioException && e.type == DioExceptionType.cancel) return null;
      debugPrint('HollywoodDirectResolver visitor login failed: $e');
    }
    return null;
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
    // Hollywood Direct CDN is exclusively for Western/Hollywood content.
    // If the title contains Arabic script, return null immediately.
    if (RegExp(r'[\u0600-\u06FF]').hasMatch(title)) {
      return null;
    }

    try {
      final token = await _ensureToken(cancelToken: cancelToken);
      if (token == null) return null;

      final cleanTitle = _sanitizeSearchQuery(title);
      final searchTs = DateTime.now().millisecondsSinceEpoch;
      final searchPath = '/wefeed-mobile-bff/subject-api/search';
      final searchBody = json.encode({
        'keyword': cleanTitle,
        'type': isTv ? 2 : 1,
        'page': 1,
        'pageSize': 5,
      });

      final searchSig = _generateTrSignature(
        method: 'POST',
        path: searchPath,
        timestamp: searchTs,
        body: searchBody,
      );

      final searchRes = await _dio.post(
        '$baseUrl$searchPath',
        data: searchBody,
        cancelToken: cancelToken,
        options: Options(headers: _signedHeaders(timestamp: searchTs, signature: searchSig, token: token)),
      );

      if (searchRes.data is! Map<String, dynamic>) return null;
      final searchData = searchRes.data['data'] as Map<String, dynamic>?;
      final items = (searchData?['items'] ?? searchData?['results']) as List<dynamic>?;
      if (items == null || items.isEmpty) return null;

      final tmdb = _tmdbService ?? (ServiceLocator.instance.isInitialized ? ServiceLocator.instance.tmdbService : null);
      final aliases = await tmdb
              ?.getVerifiedAliases(tmdbId, isTv: isTv, primaryTitle: title)
              .timeout(const Duration(milliseconds: 1500), onTimeout: () => {title}) ??
          {title};

      int? runtime = expectedRuntimeMinutes;
      bool isShort = isShortFilm;
      String? resolvedLang = originalLanguage;
      if (runtime == null && !isTv && tmdb != null) {
        final details = await tmdb.getMediaDetails(tmdbId, isTv: isTv).timeout(
          const Duration(milliseconds: 1200),
          onTimeout: () => (runtime: null, status: null, digitalReleaseDate: null, originalLanguage: null),
        );
        runtime = details.runtime;
        resolvedLang ??= details.originalLanguage;
        if (runtime != null && runtime < 40) isShort = true;
      }

      if (!isTv) {
        return await _resolveMovieStream(
          title: title,
          aliases: aliases,
          items: items,
          token: token,
          year: year,
          expectedRuntimeMinutes: runtime,
          isShortFilm: isShort,
          originalLanguage: resolvedLang,
          cancelToken: cancelToken,
        );
      } else {
        return await _resolveTvStream(
          title: title,
          aliases: aliases,
          items: items,
          token: token,
          season: season ?? 1,
          episode: episode ?? 1,
          year: year,
          originalLanguage: resolvedLang,
          cancelToken: cancelToken,
        );
      }
    } catch (e) {
      if (e is DioException && e.type == DioExceptionType.cancel) return null;
      debugPrint('HollywoodDirectResolver resolve failed: $e');
      return null;
    }
  }

  static const int _minMovieDurationSeconds = 2400; // 40 minutes floor for feature films
  static const int _minTvDurationSeconds = 300; // 5 minutes floor for TV episodes

  /// Validates that a video stream is genuine media and not an app update promotional clip, trailer, or YouTube video.
  static bool _isAdOrPromo(
    String url, {
    dynamic size,
    dynamic duration,
    bool isTv = false,
    bool isShortFilm = false,
  }) {
    if (url.contains('/other/') || url.contains('aoneroom.com/other/')) return true;
    if (url.contains('80da52722ee7de7a4303290af6783424')) return true;
    if (duration != null) {
      final d = duration is num ? duration : num.tryParse(duration.toString());
      if (d != null && d > 0) {
        if (isTv) {
          if (d < _minTvDurationSeconds) return true;
        } else if (!isShortFilm) {
          // Hard floor: reject video clips under 40 minutes for feature films
          if (d < _minMovieDurationSeconds) return true;
        }
      }
    }
    if (size != null) {
      final s = size is num ? size : num.tryParse(size.toString());
      if (s != null && s > 0 && s < 25000000) return true;
    }
    return false;
  }

  /// Resolves direct movie streams from candidate items and play-info.
  Future<StreamSource?> _resolveMovieStream({
    required String title,
    required Set<String> aliases,
    required List<dynamic> items,
    required String token,
    int? year,
    int? expectedRuntimeMinutes,
    bool isShortFilm = false,
    String? originalLanguage,
    CancelToken? cancelToken,
  }) async {
    final scoredCandidates = <({Map<String, dynamic> item, String subjectId, double score})>[];

    for (final rawItem in items) {
      if (rawItem is! Map<String, dynamic>) continue;
      final subjectId = rawItem['subjectId']?.toString() ?? rawItem['id']?.toString();
      if (subjectId == null || subjectId.isEmpty) continue;

      final candTitle = (rawItem['title'] ?? '').toString();
      final releaseDate = (rawItem['releaseDate'] ?? rawItem['year'] ?? '').toString();
      final candDur = rawItem['duration'];

      final verification = MediaVerifier.verifyCandidate(
        validAliases: aliases,
        candidateTitle: candTitle,
        fullContext: releaseDate,
        releaseYear: year,
        isTv: false,
        candidateDuration: candDur,
        expectedRuntimeMinutes: expectedRuntimeMinutes,
        isShortFilm: isShortFilm,
        originalLanguage: originalLanguage ?? 'en',
        acceptanceThreshold: 0.60,
      );

      debugPrint('[HollywoodDirectResolver] Candidate "$candTitle" ($releaseDate, dur: $candDur) score: ${verification.score.toStringAsFixed(2)} (accepted: ${verification.isAccepted}) vs aliases $aliases');

      if (verification.isAccepted) {
        scoredCandidates.add((item: rawItem, subjectId: subjectId, score: verification.score));
      }
    }

    if (scoredCandidates.isEmpty) {
      debugPrint('[HollywoodDirectResolver] No candidate met minimum score threshold (>= 0.60) for "$title" (year: $year)');
      return null;
    }

    // Sort descending by score (highest score first)
    scoredCandidates.sort((a, b) => b.score.compareTo(a.score));

    // Evaluate each candidate in ranked order; return streams from the best match only
    for (final candidate in scoredCandidates.take(5)) {
      if (cancelToken != null && cancelToken.isCancelled) break;
      final subjectItem = candidate.item;
      final subjectId = candidate.subjectId;
      final candidateUrls = <String>[];

      // 1. Extract any pre-resolved download links in resourceDetectors for this subject
      final detectors = subjectItem['resourceDetectors'] as List<dynamic>?;
      if (detectors != null) {
        for (final d in detectors) {
          if (d is! Map<String, dynamic>) continue;
          final dUrl = d['downloadUrl'] as String?;
          if (dUrl != null &&
              dUrl.startsWith('http') &&
              !_isAdOrPromo(dUrl, isTv: false, isShortFilm: isShortFilm)) {
            candidateUrls.add(dUrl);
          }
          final resList = d['resolutionList'] as List<dynamic>?;
          if (resList != null) {
            for (final r in resList) {
              if (r is! Map<String, dynamic>) continue;
              final link = (r['resourceLink'] ?? r['downloadUrl']) as String?;
              final rSize = r['size'];
              final rDur = r['duration'];
              if (link != null &&
                  link.startsWith('http') &&
                  !_isAdOrPromo(link, size: rSize, duration: rDur, isTv: false, isShortFilm: isShortFilm)) {
                candidateUrls.add(link);
              }
            }
          }
        }
      }

      // 2. Query play-info for direct master CDN streams for this subject
      try {
        final playTs = DateTime.now().millisecondsSinceEpoch;
        final host = Uri.parse(baseUrl).host;
        final Map<String, String> params = {
          'host': host.isNotEmpty ? host : 'apig.inmoviebox.com',
          'subjectId': subjectId,
        };
        final sortedKeys = params.keys.toList()..sort();
        final sortedQuery = sortedKeys.map((k) => '$k=${params[k]}').join('&');
        final playPath = '/wefeed-mobile-bff/subject-api/play-info';

        final playSig = _generateTrSignature(
          method: 'GET',
          path: playPath,
          timestamp: playTs,
          queryParams: params,
        );

        final playRes = await _dio.get(
          '$baseUrl$playPath?$sortedQuery',
          cancelToken: cancelToken,
          options: Options(headers: _signedHeaders(timestamp: playTs, signature: playSig, token: token)),
        );

        if (playRes.data is Map<String, dynamic>) {
          final throttle = playRes.data['data']?['cdnThrottleLevel'] as int?;
          final streams = (playRes.data['data']?['streams'] ??
              playRes.data['data']?['list']) as List<dynamic>?;
          if (streams != null) {
            for (final s in streams) {
              if (s is! Map<String, dynamic>) continue;
              final sUrl = s['url'] as String?;
              final sSize = s['size'];
              final sDur = s['duration'];
              if (sUrl != null &&
                  sUrl.startsWith('http') &&
                  !_isAdOrPromo(sUrl, size: sSize, duration: sDur, isTv: false, isShortFilm: isShortFilm)) {
                candidateUrls.add(sUrl);
              }
            }
          }
          if (candidateUrls.isEmpty) {
            debugPrint('[HollywoodDirectResolver] Movie subjectId=$subjectId yielded 0 valid URLs (throttle: $throttle, rawStreams: ${streams?.length ?? 0})');
          }
        }
      } catch (e) {
        debugPrint('HollywoodDirectResolver play-info error for $subjectId: $e');
      }

      if (candidateUrls.isNotEmpty) {
        // Prioritize unthrottled AWS CloudFront CDN (macdn) over rate-limited edge nodes (bcdn)
        candidateUrls.sort((a, b) {
          final aScore = a.contains('macdn.') ? 0 : (a.contains('bcdn') ? 2 : 1);
          final bScore = b.contains('macdn.') ? 0 : (b.contains('bcdn') ? 2 : 1);
          return aScore.compareTo(bScore);
        });

        final primaryUrl = candidateUrls.first;
        final backups = candidateUrls
            .skip(1)
            .map((u) => StreamSource(
                  url: u,
                  serverName: '$name (Mirror)',
                  quality: '1080p',
                  headers: {
                    'User-Agent': 'ExoPlayerLib/2.19.1',
                    'Referer': 'https://www.movieboxpro.app/',
                  },
                ))
            .toList();

        return StreamSource(
          url: primaryUrl,
          serverName: '$name (1080p FastCDN)',
          quality: '1080p',
          headers: {
            'User-Agent': 'ExoPlayerLib/2.19.1',
            'Referer': 'https://www.movieboxpro.app/',
          },
          backupSources: backups,
        );
      }
    }

    return null;
  }

  /// Resolves TV series episode streams using resource/v2 and play-info.
  Future<StreamSource?> _resolveTvStream({
    required String title,
    required Set<String> aliases,
    required List<dynamic> items,
    required String token,
    required int season,
    required int episode,
    int? year,
    String? originalLanguage,
    CancelToken? cancelToken,
  }) async {
    final scoredCandidates = <({Map<String, dynamic> item, String subjectId, double score})>[];

    for (final rawItem in items) {
      if (rawItem is! Map<String, dynamic>) continue;
      final subjectId = rawItem['subjectId']?.toString() ?? rawItem['id']?.toString();
      if (subjectId == null || subjectId.isEmpty) continue;

      final candTitle = (rawItem['title'] ?? '').toString();
      final releaseDate = (rawItem['releaseDate'] ?? rawItem['year'] ?? '').toString();

      final verification = MediaVerifier.verifyCandidate(
        validAliases: aliases,
        candidateTitle: candTitle,
        fullContext: releaseDate,
        releaseYear: year,
        isTv: true,
        season: season,
        episode: episode,
        originalLanguage: originalLanguage ?? 'en',
        acceptanceThreshold: 0.60,
      );

      debugPrint('[HollywoodDirectResolver] TV Candidate "$candTitle" ($releaseDate) score: ${verification.score.toStringAsFixed(2)} (accepted: ${verification.isAccepted}) vs aliases $aliases');

      if (verification.isAccepted) {
        scoredCandidates.add((item: rawItem, subjectId: subjectId, score: verification.score));
      }
    }

    if (scoredCandidates.isEmpty) {
      debugPrint('[HollywoodDirectResolver] No TV candidate met minimum score threshold (>= 0.60) for "$title" (year: $year)');
      return null;
    }

    // Sort descending by score
    scoredCandidates.sort((a, b) => b.score.compareTo(a.score));

    final host = Uri.parse(baseUrl).host;
    final defaultHost = host.isNotEmpty ? host : 'apig.inmoviebox.com';

    for (final candidate in scoredCandidates.take(3)) {
      if (cancelToken != null && cancelToken.isCancelled) break;
      final subjectId = candidate.subjectId;
      final candidateUrls = <String>[];

      // 1. Try resource/v2 mirror search for exact season and episode
      try {
        final resTs = DateTime.now().millisecondsSinceEpoch;
        final Map<String, String> params = {
          'all': '0',
          'endPosition': '1',
          'epFrom': episode.toString(),
          'epTo': episode.toString(),
          'host': defaultHost,
          'isVip': 'false',
          'page': '1',
          'pagerMode': '2',
          'perPage': '10',
          'resolution': '0',
          'se': season.toString(),
          'startPosition': '1',
          'subjectId': subjectId,
        };
        final sortedKeys = params.keys.toList()..sort();
        final sortedQuery = sortedKeys.map((k) => '$k=${params[k]}').join('&');
        final resPath = '/wefeed-mobile-bff/subject-api/resource/v2';

        final resSig = _generateTrSignature(
          method: 'GET',
          path: resPath,
          timestamp: resTs,
          queryParams: params,
        );

        final resourceRes = await _dio.get(
          '$baseUrl$resPath?$sortedQuery',
          cancelToken: cancelToken,
          options: Options(headers: _signedHeaders(timestamp: resTs, signature: resSig, token: token)),
        );

        if (resourceRes.data is Map<String, dynamic>) {
          final list = resourceRes.data['data']?['list'] as List<dynamic>?;
          if (list != null) {
            for (final item in list) {
              if (item is! Map<String, dynamic>) continue;
              final dUrl = (item['downloadUrl'] ?? item['resourceLink']) as String?;
              final iSize = item['size'];
              final iDur = item['duration'];
              if (dUrl != null &&
                  dUrl.startsWith('http') &&
                  !_isAdOrPromo(dUrl, size: iSize, duration: iDur, isTv: true)) {
                candidateUrls.add(dUrl);
              }
            }
          }
        }
      } catch (e) {
        debugPrint('HollywoodDirectResolver resource/v2 error: $e');
      }

      // 2. Also try play-info with se and ep
      try {
        final playTs = DateTime.now().millisecondsSinceEpoch;
        final Map<String, String> playParams = {
          'ep': episode.toString(),
          'host': defaultHost,
          'se': season.toString(),
          'subjectId': subjectId,
        };
        final sortedKeys = playParams.keys.toList()..sort();
        final sortedQuery = sortedKeys.map((k) => '$k=${playParams[k]}').join('&');
        final playPath = '/wefeed-mobile-bff/subject-api/play-info';

        final playSig = _generateTrSignature(
          method: 'GET',
          path: playPath,
          timestamp: playTs,
          queryParams: playParams,
        );

        final playRes = await _dio.get(
          '$baseUrl$playPath?$sortedQuery',
          cancelToken: cancelToken,
          options: Options(headers: _signedHeaders(timestamp: playTs, signature: playSig, token: token)),
        );

        if (playRes.data is Map<String, dynamic>) {
          final throttle = playRes.data['data']?['cdnThrottleLevel'] as int?;
          final streams = (playRes.data['data']?['streams'] ??
              playRes.data['data']?['list']) as List<dynamic>?;
          if (streams != null) {
            for (final s in streams) {
              if (s is! Map<String, dynamic>) continue;
              final sUrl = s['url'] as String?;
              final sSize = s['size'];
              final sDur = s['duration'];
              if (sUrl != null &&
                  sUrl.startsWith('http') &&
                  !_isAdOrPromo(sUrl, size: sSize, duration: sDur, isTv: true)) {
                candidateUrls.add(sUrl);
              }
            }
          }
          if (candidateUrls.isEmpty) {
            debugPrint('[HollywoodDirectResolver] TV subjectId=$subjectId S${season}E$episode yielded 0 valid URLs (throttle: $throttle, rawStreams: ${streams?.length ?? 0})');
          }
        }
      } catch (e) {
        debugPrint('HollywoodDirectResolver play-info TV error: $e');
      }

      if (candidateUrls.isNotEmpty) {
        candidateUrls.sort((a, b) {
          final aScore = a.contains('macdn.') ? 0 : (a.contains('bcdn') ? 2 : 1);
          final bScore = b.contains('macdn.') ? 0 : (b.contains('bcdn') ? 2 : 1);
          return aScore.compareTo(bScore);
        });

        final primaryUrl = candidateUrls.first;
        final backups = candidateUrls
            .skip(1)
            .map((u) => StreamSource(
                  url: u,
                  serverName: '$name (S${season}E$episode Mirror)',
                  quality: '1080p',
                  headers: {
                    'User-Agent': 'ExoPlayerLib/2.19.1',
                    'Referer': 'https://www.movieboxpro.app/',
                  },
                ))
            .toList();

        return StreamSource(
          url: primaryUrl,
          serverName: '$name (S${season}E$episode)',
          quality: '1080p',
          headers: {
            'User-Agent': 'ExoPlayerLib/2.19.1',
            'Referer': 'https://www.movieboxpro.app/',
          },
          backupSources: backups,
        );
      }
    }

    return null;
  }

  /// Sanitizes search titles by stripping years, colons, and special characters.
  String _sanitizeSearchQuery(String title) {
    return title
        .replaceAll(RegExp(r'\(\d{4}\)'), '')
        .replaceAll(RegExp(r'[:\-_–]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
