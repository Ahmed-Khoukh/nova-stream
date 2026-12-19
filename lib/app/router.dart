import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../core/database/app_database.dart';
import '../features/dashboard/ui/dashboard_screen.dart';
import '../features/live_tv/ui/live_tv_screen.dart';
import '../features/movies/ui/movies_screen.dart';
import '../features/onboarding/ui/connect_screen.dart';
import '../features/player/ui/production_player_screen.dart';
import '../features/vod/domain/models/stream_source.dart';
import '../features/vod/data/sources/open_subtitles_service.dart';
import '../features/vod/ui/cinema_player_screen.dart';
import 'tv_navigation_shell.dart';

final GoRouter appRouter = GoRouter(
  initialLocation: '/connect',
  routes: [
    GoRoute(
      path: '/connect',
      builder: (context, state) => const ConnectScreen(),
    ),
    ShellRoute(
      builder: (context, state, child) => TvNavigationShell(
        location: state.uri.toString(),
        child: child,
      ),
      routes: [
        GoRoute(
          path: '/dashboard',
          builder: (context, state) => const DashboardScreen(),
        ),
        GoRoute(
          path: '/live',
          builder: (context, state) => const LiveTvScreen(),
        ),
        GoRoute(
          path: '/movies',
          builder: (context, state) {
            final tab = state.uri.queryParameters['tab'];
            return MoviesScreen(
              key: ValueKey(state.uri.toString()),
              initialTabParam: tab,
            );
          },
        ),
      ],
    ),
    GoRoute(
      path: '/player',
      builder: (context, state) {
        final extra = state.extra as Map<String, dynamic>? ?? {};
        return ProductionPlayerScreen(
          tmdbId: extra['tmdbId'] as int?,
          streamId: extra['streamId'] as String?,
          streamUrl: extra['streamUrl'] as String? ?? '',
          title: (extra['title'] ?? extra['channelName']) as String? ?? 'Media Stream',
          categoryName: extra['categoryName'] as String? ?? 'General',
          isLive: extra['isLive'] as bool? ?? false,
          httpHeaders: extra['httpHeaders'] as Map<String, String>?,
          episodeTitle: extra['episodeTitle'] as String?,
          season: extra['season'] as int?,
          episode: extra['episode'] as int?,
          backupSources: extra['backupSources'] as List<StreamSource>?,
          subtitleUrl: extra['subtitleUrl'] as String?,
          availableSubtitles: extra['subtitles'] as List<SubtitleItem>?,
          originalLanguage: extra['originalLanguage'] as String?,
          channelList: extra['channelList'] as List<StreamEntry>?,
          channelIndex: extra['channelIndex'] as int?,
          expectedDurationMinutes: extra['expectedDurationMinutes'] as int?,
          isShortFilm: extra['isShortFilm'] as bool? ?? false,
          primaryAudioType: extra['audioType'] as StreamAudioType? ?? StreamAudioType.original,
          initialPositionSeconds: extra['initialPositionSeconds'] as int?,
          posterUrl: extra['posterUrl'] as String?,
        );
      },
    ),
    GoRoute(
      path: '/cinema-player',
      builder: (context, state) {
        final extra = state.extra as Map<String, dynamic>? ?? {};
        return CinemaPlayerScreen(
          tmdbId: extra['tmdbId'] as int? ?? 0,
          title: extra['title'] as String? ?? 'Cinema Stream',
          isTv: extra['isTv'] as bool? ?? false,
          season: extra['season'] as int?,
          episode: extra['episode'] as int?,
          episodeTitle: extra['episodeTitle'] as String?,
        );
      },
    ),
  ],
  errorBuilder: (context, state) => Scaffold(
    body: Center(
      child: Text('Route not found: ${state.uri}'),
    ),
  ),
);
