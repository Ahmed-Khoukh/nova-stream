import 'package:flutter/foundation.dart';
import '../../../../core/constants/free_legal_channels.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/models/parsed_stream_item.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/network/network_exceptions.dart';
import '../../../../core/security/session_vault.dart';
import '../../../../core/utils/m3u_parser.dart';
import '../../domain/models/playlist_source.dart';
import '../../domain/repositories/i_playlist_repository.dart';
import '../sources/xtream_service.dart';

class PlaylistRepository implements IPlaylistRepository {
  final XtreamService xtreamService;
  final ApiClient apiClient;
  final AppDatabase database;
  final SessionVault sessionVault;

  PlaylistSource? _activeSession;

  @override
  PlaylistSource? get activeSession => _activeSession;

  PlaylistRepository({
    required this.xtreamService,
    required this.apiClient,
    required this.database,
    SessionVault? customSessionVault,
  }) : sessionVault = customSessionVault ?? SessionVault();

  @override
  Future<PlaylistSource?> getSavedSession() async {
    final session = await sessionVault.loadSession();
    _activeSession = session;
    return session;
  }

  @override
  Future<void> clearSession() async {
    _activeSession = null;
    await Future.wait([
      sessionVault.clearSession(),
      database.clearPlaylistCatalog(),
    ]);
  }

  static Map<String, String> _categoryMap(List<Map<String, dynamic>> rawCats) {
    final map = <String, String>{};
    for (final c in rawCats) {
      final id = c['category_id']?.toString();
      final name = c['category_name']?.toString().trim();
      if (id != null && name != null && name.isNotEmpty) {
        map[id] = name;
      }
    }
    return map;
  }

  static final RegExp _numericOnlyRegex = RegExp(r'^\d+$');

  static List<ParsedStreamItem> _applyCategories(
    List<ParsedStreamItem> items,
    Map<String, String> categoryMap,
  ) {
    return items.map((s) {
      final raw = s.categoryName.trim();
      final humanCategory = categoryMap[raw];
      if (humanCategory != null && humanCategory.isNotEmpty) {
        return s.copyWith(categoryName: humanCategory);
      }
      if (raw.isEmpty || _numericOnlyRegex.hasMatch(raw)) {
        return s.copyWith(categoryName: 'Uncategorized');
      }
      return s;
    }).toList();
  }

  @override
  Future<PlaylistSource> loginXtream({
    required String serverUrl,
    required String username,
    required String password,
    void Function(String message)? onProgress,
  }) async {
    onProgress?.call('Authenticating with IPTV server...');
    final account = await xtreamService.authenticate(
      serverUrl: serverUrl,
      username: username,
      password: password,
    );

    onProgress?.call('Fetching categories...');
    Object? firstStreamError;

    Future<List<T>> captureError<T>(Future<List<T>> Function() fetch) async {
      try {
        return await fetch();
      } catch (e) {
        debugPrint('[PlaylistRepository] Xtream fetch error: $e');
        firstStreamError ??= e;
        return <T>[];
      }
    }

    final catResults = await Future.wait([
      xtreamService
          .getLiveCategories(serverUrl: serverUrl, username: username, password: password)
          .catchError((_) => <Map<String, dynamic>>[]),
      xtreamService
          .getVodCategories(serverUrl: serverUrl, username: username, password: password)
          .catchError((_) => <Map<String, dynamic>>[]),
      xtreamService
          .getSeriesCategories(serverUrl: serverUrl, username: username, password: password)
          .catchError((_) => <Map<String, dynamic>>[]),
    ]);

    final liveCatMap = _categoryMap(catResults[0]);
    final vodCatMap = _categoryMap(catResults[1]);
    final seriesCatMap = _categoryMap(catResults[2]);

    onProgress?.call('Fetching Live TV channels...');
    final rawLive = await captureError(
      () => xtreamService.getLiveStreams(
        serverUrl: serverUrl,
        username: username,
        password: password,
      ),
    );
    onProgress?.call('Fetching Movies catalog...');
    final rawVod = await captureError(
      () => xtreamService.getVodStreams(
        serverUrl: serverUrl,
        username: username,
        password: password,
      ),
    );
    onProgress?.call('Fetching TV Series catalog...');
    final rawSeries = await captureError(
      () => xtreamService.getSeries(
        serverUrl: serverUrl,
        username: username,
        password: password,
      ),
    );

    final liveStreams = _applyCategories(rawLive, liveCatMap);
    final vodStreams = _applyCategories(rawVod, vodCatMap);
    final seriesStreams = _applyCategories(rawSeries, seriesCatMap);

    final allItems = [...liveStreams, ...vodStreams, ...seriesStreams];
    if (allItems.isEmpty) {
      if (firstStreamError != null) {
        throw firstStreamError!;
      }
      throw const BadResponseNetworkException(
        'No stream channels or VOD movies returned by the IPTV server.',
      );
    }

    onProgress?.call('Indexing ${allItems.length} items into local database...');
    await database.replaceCatalogPreservingUserState(allItems);

    final source = PlaylistSource(
      id: 'xtream_${DateTime.now().millisecondsSinceEpoch}',
      name: account.username,
      type: PlaylistType.xtream,
      serverUrl: account.serverUrl,
      username: username,
      password: password,
      createdAt: DateTime.now(),
      expiresAt: account.expirationDate,
    );

    await sessionVault.saveSession(source);
    _activeSession = source;
    return source;
  }

  @override
  Future<PlaylistSource> ingestM3u({
    required String name,
    required String contentOrUrl,
    bool isUrl = true,
    void Function(String message)? onProgress,
  }) async {
    String rawM3u = contentOrUrl;

    if (isUrl) {
      onProgress?.call('Downloading M3U playlist file...');
      rawM3u = await apiClient.fetchRawText(contentOrUrl);
    }

    onProgress?.call('Parsing channels in background Isolate...');
    final items = await M3UParser.parse(rawM3u);
    if (items.isEmpty) {
      throw const BadResponseNetworkException(
        'The provided M3U content contains zero playable stream URLs.',
      );
    }

    onProgress?.call('Storing ${items.length} channels locally...');
    await database.replaceCatalogPreservingUserState(items);

    final source = PlaylistSource(
      id: 'm3u_${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      type: PlaylistType.m3u,
      m3uUrl: isUrl ? contentOrUrl : null,
      createdAt: DateTime.now(),
    );

    await sessionVault.saveSession(source);
    _activeSession = source;
    return source;
  }

  @override
  Future<PlaylistSource> loadFreeLegalDemo({
    void Function(String message)? onProgress,
  }) async {
    onProgress?.call('Indexing free starter channels...');
    await database.replaceCatalogPreservingUserState(FreeLegalChannels.channels);

    final source = PlaylistSource(
      id: 'free_demo',
      name: 'Free International Feeds',
      type: PlaylistType.freeDemo,
      createdAt: DateTime.now(),
    );

    await sessionVault.saveSession(source);
    _activeSession = source;
    return source;
  }
}
