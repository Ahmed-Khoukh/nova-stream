import '../database/app_database.dart';
import '../network/api_client.dart';
import '../security/session_vault.dart';
import '../services/app_update_service.dart';
import '../../features/onboarding/data/repositories/playlist_repository.dart';
import '../../features/onboarding/data/sources/xtream_service.dart';
import '../../features/onboarding/domain/repositories/i_playlist_repository.dart';
import '../../features/vod/data/sources/community_stream_resolver.dart';
import '../../features/vod/data/sources/hollywood_direct_resolver.dart';
import '../../features/vod/data/sources/stremio_http_resolver.dart';
import '../../features/vod/data/sources/stream_racer_service.dart';
import '../../features/vod/data/sources/cyberlocker_extractors.dart';
import '../../features/vod/data/sources/headless_stream_sniffer.dart';
import '../../features/vod/data/sources/stream_health_checker.dart';
import '../../features/vod/data/sources/tmdb_service.dart';
import '../../features/vod/data/sources/torrserver_stream_provider.dart';
import '../../features/vod/data/sources/unified_subtitle_service.dart';

/// ServiceLocator manages singleton service instances for NovaStream.
class ServiceLocator {
  ServiceLocator._();

  static final ServiceLocator instance = ServiceLocator._();

  late final AppDatabase database;
  late final SessionVault sessionVault;
  late final ApiClient apiClient;
  late final XtreamService xtreamService;
  late final IPlaylistRepository playlistRepository;
  late final TmdbService tmdbService;
  late final CommunityStreamResolver communityStreamResolver = CommunityStreamResolver();
  late final StreamHealthChecker streamHealthChecker = StreamHealthChecker();
  late final StreamRacerService streamRacerService = StreamRacerService(
    providers: [
      HollywoodDirectResolver(customTmdbService: tmdbService),
      StremioHttpResolver(customTmdbService: tmdbService),
      TurkishArabDramaResolver(communityResolver: communityStreamResolver),
    ],
    customHealthChecker: streamHealthChecker,
  );
  late final UnifiedSubtitleService unifiedSubtitleService = UnifiedSubtitleService(
    tmdbService: tmdbService,
    dio: apiClient.dio,
  );
  late final HeadlessStreamSniffer headlessStreamSniffer =
      HeadlessStreamSniffer(healthChecker: streamHealthChecker);
  late final TorrServerStreamProvider torrServerProvider =
      TorrServerStreamProvider(customTmdbService: tmdbService);
  final AppUpdateService appUpdateService = AppUpdateService();

  bool _isInitialized = false;
  bool get isInitialized => _isInitialized;

  void init() {
    if (_isInitialized) return;

    database = AppDatabase();
    sessionVault = SessionVault();
    apiClient = ApiClient();
    xtreamService = XtreamService(apiClient: apiClient);
    playlistRepository = PlaylistRepository(
      xtreamService: xtreamService,
      apiClient: apiClient,
      database: database,
      customSessionVault: sessionVault,
    );
    tmdbService = TmdbService(dio: apiClient.dio);

    _isInitialized = true;
  }
}

