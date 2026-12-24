import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:nova_iptv/app/tv_navigation_shell.dart';
import 'package:nova_iptv/core/database/app_database.dart';
import 'package:nova_iptv/core/di/service_locator.dart';
import 'package:nova_iptv/core/theme/app_colors.dart';
import 'package:nova_iptv/core/widgets/app_update_dialog.dart';
import 'package:nova_iptv/core/widgets/tv_focusable.dart';
import 'package:nova_iptv/features/onboarding/data/sources/xtream_service.dart';
import 'package:nova_iptv/features/onboarding/domain/models/playlist_source.dart';
import 'package:nova_iptv/features/onboarding/logic/auth_cubit.dart';
import 'package:nova_iptv/features/onboarding/logic/auth_state.dart';
import 'package:nova_iptv/features/vod/domain/models/stream_source.dart';
import 'package:nova_iptv/features/vod/logic/stream_playback_launcher.dart';
import '../logic/dashboard_cubit.dart';
import '../logic/dashboard_state.dart';

class DashboardScreen extends StatelessWidget {
  final DashboardCubit? cubit;

  const DashboardScreen({super.key, this.cubit});

  @override
  Widget build(BuildContext context) {
    if (cubit != null) {
      return BlocProvider.value(
        value: cubit!,
        child: const _DashboardView(),
      );
    }
    return BlocProvider(
      create: (_) => DashboardCubit(),
      child: const _DashboardView(),
    );
  }
}

class _DashboardView extends StatefulWidget {
  const _DashboardView();

  @override
  State<_DashboardView> createState() => _DashboardViewState();
}

class _DashboardViewState extends State<_DashboardView> {
  static final RegExp _tmdbIdRegex = RegExp(r'^tmdb_(\d+)(?:_s(\d+)_e(\d+))?$');
  static final RegExp _xtreamEpisodeIdRegex = RegExp(r'_s(\d+)_e(\d+)_ep_');
  static final RegExp _arabicEpisodeSuffixRegex = RegExp(r'\s*-\s*الحلقة\s*\d+\s*$');

  bool _editingContinueWatching = false;

  void _openStream(
    BuildContext context,
    StreamEntry item, {
    List<StreamEntry>? channelList,
    int? channelIndex,
    bool useResume = false,
  }) {
    final tmdbMatch = _tmdbIdRegex.firstMatch(item.id);
    if (item.streamType == 'cinema' || tmdbMatch != null) {
      final tmdbId = tmdbMatch != null
          ? int.parse(tmdbMatch.group(1)!)
          : (int.tryParse(item.id.replaceFirst('tmdb_', '')) ?? 0);
      final season = tmdbMatch?.group(2) != null ? int.tryParse(tmdbMatch!.group(2)!) : null;
      final episode = tmdbMatch?.group(3) != null ? int.tryParse(tmdbMatch!.group(3)!) : null;
      final cleanTitle = item.title.replaceFirst(_arabicEpisodeSuffixRegex, '').trim();
      StreamPlaybackLauncher.launch(
        context: context,
        tmdbId: tmdbId,
        title: cleanTitle.isEmpty ? item.title : cleanTitle,
        isTv: season != null || episode != null,
        season: season,
        episode: episode,
        isTurkish: item.categoryName == 'Turkish Drama',
        originalLanguage: _languageFromCategory(item.categoryName),
        posterUrl: item.logoUrl,
        initialPositionSeconds: useResume ? item.lastPositionSeconds : null,
      );
      return;
    }

    final activeSource = AuthCubit.activeSessionOf(context);
    final resolvedUrl = XtreamService.resolveStreamUrl(item.streamUrl, activeSource);
    final hlsBackup = item.streamType == 'live' ? XtreamService.hlsBackupForLiveUrl(resolvedUrl) : null;
    final xtMatch = _xtreamEpisodeIdRegex.firstMatch(item.id);
    final xtSeason = xtMatch?.group(1) != null ? int.tryParse(xtMatch!.group(1)!) : null;
    final xtEpisode = xtMatch?.group(2) != null ? int.tryParse(xtMatch!.group(2)!) : null;

    context.push(
      '/player',
      extra: {
        'streamId': item.id,
        'streamUrl': resolvedUrl,
        'title': item.title,
        'categoryName': item.categoryName,
        'isLive': item.streamType == 'live',
        'season': ?xtSeason,
        'episode': ?xtEpisode,
        if (hlsBackup != null)
          'backupSources': [
            StreamSource(url: hlsBackup, serverName: 'Xtream HLS', quality: 'HD'),
          ],
        if (useResume) 'initialPositionSeconds': item.lastPositionSeconds,
        'posterUrl': item.logoUrl,
        'channelList': ?channelList,
        'channelIndex': ?channelIndex,
      },
    );
  }

  String? _languageFromCategory(String category) {
    switch (category) {
      case 'Anime Series':
      case 'Anime Movies':
        return 'ja';
      case 'K-Drama':
      case 'Korean Cinema':
        return 'ko';
      case 'Turkish Drama':
        return 'tr';
      case 'Arabic Series':
      case 'Arabic Cinema':
        return 'ar';
      default:
        return null;
    }
  }

  String _formatRemainingTime(int remainingSeconds) {
    if (remainingSeconds <= 0) return 'Resume';
    final totalMins = (remainingSeconds / 60).ceil();
    if (totalMins < 60) return '${totalMins}m left';
    final h = totalMins ~/ 60;
    final m = totalMins % 60;
    return m == 0 ? '${h}h left' : '${h}h ${m}m left';
  }

  String _playlistLabel(PlaylistSource? source) {
    if (source == null) return 'Free Demo';
    return switch (source.type) {
      PlaylistType.xtream => 'Xtream • ${source.name}',
      PlaylistType.m3u => 'M3U • ${source.name}',
      PlaylistType.freeDemo => 'Free Demo',
    };
  }

  Widget _buildBody(BuildContext context, AuthCubit? authCubit, AuthState? authState) {
    final activeSource = authState is AuthSuccess
        ? authState.source
        : (ServiceLocator.instance.isInitialized
            ? ServiceLocator.instance.playlistRepository.activeSession
            : null);
    final isCustomPlaylist = activeSource != null && activeSource.type != PlaylistType.freeDemo;
    final isExpired = activeSource?.expiresAt != null && activeSource!.expiresAt!.isBefore(DateTime.now());
    final isRefreshing = authState is AuthLoading;

    return SafeArea(
      child: BlocBuilder<DashboardCubit, DashboardState>(
        builder: (context, state) {
          if (state.isLoading && state.spotlightItem == null && state.favorites.isEmpty) {
            return const Center(child: CircularProgressIndicator(color: AppColors.primary));
          }

          final continueWatching = state.continueWatching;
          final isEditing = _editingContinueWatching && continueWatching.isNotEmpty;
          final liveFavs = state.favorites.where((f) => f.streamType == 'live').toList();
          final inTvShell = TvShellScope.isActiveOf(context);
          final isTv = inTvShell || MediaQuery.sizeOf(context).width >= 840;
          final sectionTitleSize = isTv ? 22.0 : 18.0;

          final expiredBadge = Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: AppColors.error.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: AppColors.error),
            ),
            child: const Text(
              'Expired',
              style: TextStyle(
                color: AppColors.error,
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
          );
          final sessionActions = (authCubit != null && isCustomPlaylist)
              ? <Widget>[
                  TvFocusable(
                    onPressed: isRefreshing ? null : () => authCubit.refreshCurrentSession(),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      child: isRefreshing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.refresh, size: 18, color: Colors.white),
                    ),
                  ),
                  TvFocusable(
                    onPressed: () async {
                      await authCubit.logout();
                      if (context.mounted) context.go('/connect');
                    },
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      child: Icon(Icons.logout, size: 18, color: Colors.white),
                    ),
                  ),
                ]
              : const <Widget>[];

          return ListView(
            padding: isTv
                ? const EdgeInsets.fromLTRB(28, 24, 44, 28)
                : const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            children: [
              // Top Status Bar & Playlist Info
              if (inTvShell)
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              _playlistLabel(activeSource),
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: isCustomPlaylist ? AppColors.primary : AppColors.textSecondary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (isExpired) ...[
                            const SizedBox(width: 8),
                            expiredBadge,
                          ],
                        ],
                      ),
                    ),
                    if (sessionActions.isNotEmpty) ...[
                      const SizedBox(width: 12),
                      sessionActions[0],
                      const SizedBox(width: 8),
                      sessionActions[1],
                    ],
                  ],
                )
              else
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.asset(
                            'assets/icon/app_icon.png',
                            width: 40,
                            height: 40,
                            fit: BoxFit.cover,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text(
                                'NovaStream Cinema Hub',
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textPrimary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      _playlistLabel(activeSource),
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: isCustomPlaylist ? AppColors.primary : AppColors.textSecondary,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (isExpired) ...[
                                    const SizedBox(width: 8),
                                    expiredBadge,
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ...sessionActions,
                        TvFocusable(
                          onPressed: () => checkAndShowUpdateDialog(context),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            child: Icon(Icons.system_update_rounded, size: 18, color: Colors.white),
                          ),
                        ),
                        TvFocusable(
                          onPressed: () => context.push('/connect'),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.swap_horiz, size: 18, color: Colors.white),
                                SizedBox(width: 6),
                                Text(
                                  'Switch Playlist',
                                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              const SizedBox(height: 20),

                // Error Banner with Retry
                if (state.errorMessage != null) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: AppColors.error.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.error.withValues(alpha: 0.5)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline, color: AppColors.error, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            state.errorMessage!,
                            style: const TextStyle(color: AppColors.textPrimary, fontSize: 13),
                          ),
                        ),
                        const SizedBox(width: 8),
                        TvFocusable(
                          onPressed: () => context.read<DashboardCubit>().loadDashboard(),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            child: Text(
                              'Retry',
                              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // Hero Spotlight Banner
                if (state.spotlightItem != null) ...[
                  _HeroSpotlightBanner(
                    item: state.spotlightItem!,
                    onPlay: () => _openStream(context, state.spotlightItem!),
                  ),
                  const SizedBox(height: 28),
                ],

                // Quick Hub Navigation Cards Row (mobile / standalone only; TV uses left rail)
                if (!inTvShell) ...[
                  Text(
                    'Explore Hubs',
                    style: TextStyle(
                      fontSize: sectionTitleSize,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isCompact = constraints.maxWidth < 550;
                      final liveCard = _HubNavigationCard(
                        title: 'Live TV',
                        subtitle: 'Global channels & sports',
                        icon: Icons.tv,
                        accentColor: AppColors.secondary,
                        autofocus: state.spotlightItem == null,
                        onTap: () => context.push('/live'),
                      );
                      final moviesCard = _HubNavigationCard(
                        title: 'Movies & VOD',
                        subtitle: 'Cinema, 4K & action',
                        icon: Icons.movie_creation,
                        accentColor: AppColors.primary,
                        onTap: () => context.push('/movies'),
                      );

                      if (isCompact) {
                        return Column(
                          children: [
                            liveCard,
                            const SizedBox(height: 12),
                            moviesCard,
                          ],
                        );
                      }

                      return Row(
                        children: [
                          Expanded(child: liveCard),
                          const SizedBox(width: 16),
                          Expanded(child: moviesCard),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 28),
                ],

                // Continue Watching Row (if any)
                if (continueWatching.isNotEmpty) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Continue Watching',
                          style: TextStyle(
                            fontSize: sectionTitleSize,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      TvFocusable(
                        onPressed: () => setState(() => _editingContinueWatching = !isEditing),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          child: Text(
                            isEditing ? 'Done' : 'Edit',
                            style: TextStyle(
                              color: isEditing ? AppColors.error : Colors.white70,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: isTv ? 156 : 145,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      itemCount: continueWatching.length,
                      itemBuilder: (context, index) {
                        final item = continueWatching[index];
                        final tmdbMatch = _tmdbIdRegex.firstMatch(item.id);
                        final xtMatch = tmdbMatch == null ? _xtreamEpisodeIdRegex.firstMatch(item.id) : null;
                        final season = tmdbMatch?.group(2) != null
                            ? int.tryParse(tmdbMatch!.group(2)!)
                            : (xtMatch?.group(1) != null ? int.tryParse(xtMatch!.group(1)!) : null);
                        final episode = tmdbMatch?.group(3) != null
                            ? int.tryParse(tmdbMatch!.group(3)!)
                            : (xtMatch?.group(2) != null ? int.tryParse(xtMatch!.group(2)!) : null);
                        final cleanTitle = item.title.replaceFirst(_arabicEpisodeSuffixRegex, '').trim();
                        final remainingLabel = _formatRemainingTime(
                          item.durationSeconds - item.lastPositionSeconds,
                        );

                        return _ContinueWatchingCard(
                          item: item,
                          displayTitle: cleanTitle.isEmpty ? item.title : cleanTitle,
                          season: season,
                          episode: episode,
                          remainingLabel: remainingLabel,
                          isEditing: isEditing,
                          isTv: isTv,
                          onResume: () => _openStream(context, item, useResume: true),
                          onRemove: () => context.read<DashboardCubit>().removeFromContinueWatching(item.id),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 28),
                ],

                // Favorite Channels Row
                if (state.favorites.isNotEmpty) ...[
                  Text(
                    'Favorite Channels',
                    style: TextStyle(
                      fontSize: sectionTitleSize,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 100,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      itemCount: state.favorites.length,
                      itemBuilder: (context, index) {
                        final fav = state.favorites[index];
                        final liveIdx = fav.streamType == 'live' ? liveFavs.indexOf(fav) : -1;
                        return Container(
                          width: 180,
                          margin: const EdgeInsets.only(right: 12),
                          child: TvFocusable(
                            onPressed: () => _openStream(
                              context,
                              fav,
                              channelList: liveIdx >= 0 ? liveFavs : null,
                              channelIndex: liveIdx >= 0 ? liveIdx : null,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                children: [
                                  const Icon(Icons.star, color: Colors.amber, size: 22),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      fav.title,
                                      style: const TextStyle(
                                        color: AppColors.textPrimary,
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final authCubit = AuthCubit.maybeOf(context);
    if (authCubit == null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: _buildBody(context, null, null),
      );
    }

    return BlocConsumer<AuthCubit, AuthState>(
      bloc: authCubit,
      listenWhen: (previous, current) => current is AuthSuccess || current is AuthFailure,
      listener: (context, authState) {
        if (authState is AuthSuccess) {
          context.read<DashboardCubit>().loadDashboard();
        } else if (authState is AuthFailure && ModalRoute.of(context)?.isCurrent == true) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(authState.errorMessage), backgroundColor: AppColors.error),
          );
        }
      },
      builder: (context, authState) {
        return Scaffold(
          backgroundColor: AppColors.background,
          body: _buildBody(context, authCubit, authState),
        );
      },
    );
  }
}

class _HeroSpotlightBanner extends StatelessWidget {
  final StreamEntry item;
  final VoidCallback onPlay;

  const _HeroSpotlightBanner({
    required this.item,
    required this.onPlay,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 550;
        final isWideTv = constraints.maxWidth >= 700;

        if (isWideTv) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Container(
              height: 260,
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Colors.white10),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          AppColors.primaryVariant.withValues(alpha: 0.4),
                          AppColors.surface,
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                  ),
                  if (item.logoUrl != null && item.logoUrl!.isNotEmpty)
                    Opacity(
                      opacity: 0.22,
                      child: Image.network(
                        item.logoUrl!,
                        cacheWidth: 960,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          AppColors.background.withValues(alpha: 0.96),
                          AppColors.background.withValues(alpha: 0.86),
                          AppColors.background.withValues(alpha: 0.60),
                        ],
                        stops: const [0.0, 0.55, 1.0],
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
                    child: Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 520),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: AppColors.primary,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Text(
                                      'FEATURED SPOTLIGHT',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    item.title,
                                    style: const TextStyle(
                                      fontSize: 28,
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.textPrimary,
                                      height: 1.15,
                                    ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    '${item.categoryName} • High Definition Stream',
                                    style: const TextStyle(
                                      color: AppColors.textSecondary,
                                      fontSize: 15,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 18),
                                  TvFocusable(
                                    autofocus: true,
                                    onPressed: onPlay,
                                    child: const Padding(
                                      padding: EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.play_arrow, color: Colors.white, size: 22),
                                          SizedBox(width: 8),
                                          Text(
                                            'Watch Now',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 15,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (item.logoUrl != null && item.logoUrl!.isNotEmpty) ...[
                          const SizedBox(width: 24),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              width: 155,
                              height: 220,
                              color: AppColors.surfaceHighlight,
                              child: Image.network(
                                item.logoUrl!,
                                cacheWidth: 310,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => const Icon(
                                  Icons.movie,
                                  size: 48,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        return Container(
          constraints: const BoxConstraints(minHeight: 190),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(
              colors: [
                AppColors.primaryVariant.withValues(alpha: 0.35),
                AppColors.surface,
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            border: Border.all(color: Colors.white10),
          ),
          padding: EdgeInsets.all(isCompact ? 16 : 24),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'FEATURED SPOTLIGHT',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      item.title,
                      style: TextStyle(
                        fontSize: isCompact ? 20 : 26,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${item.categoryName} • High Definition Stream',
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 16),
                    TvFocusable(
                      autofocus: true,
                      onPressed: onPlay,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.play_arrow, color: Colors.white),
                            SizedBox(width: 6),
                            Text(
                              'Watch Now',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (!isCompact && item.logoUrl != null && item.logoUrl!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 16.0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      width: 130,
                      height: 180,
                      color: AppColors.surfaceHighlight,
                      child: Image.network(
                        item.logoUrl!,
                        cacheWidth: 260,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const Icon(Icons.movie, size: 48, color: AppColors.textSecondary),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _ContinueWatchingCard extends StatelessWidget {
  final StreamEntry item;
  final String displayTitle;
  final int? season;
  final int? episode;
  final String remainingLabel;
  final bool isEditing;
  final bool isTv;
  final VoidCallback onResume;
  final VoidCallback onRemove;

  const _ContinueWatchingCard({
    required this.item,
    required this.displayTitle,
    required this.season,
    required this.episode,
    required this.remainingLabel,
    required this.isEditing,
    this.isTv = false,
    required this.onResume,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final progress = item.durationSeconds > 0
        ? (item.lastPositionSeconds / item.durationSeconds).clamp(0.0, 1.0)
        : 0.0;

    return Container(
      width: isTv ? 260 : 215,
      margin: const EdgeInsets.only(right: 14),
      child: TvFocusable(
        onPressed: isEditing ? onRemove : onResume,
        onLongPress: onRemove,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (item.logoUrl != null && item.logoUrl!.isNotEmpty)
                Image.network(
                  item.logoUrl!,
                  cacheWidth: 430,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.45),
                      Colors.black.withValues(alpha: 0.90),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (season != null && episode != null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withValues(alpha: 0.85),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'S${season.toString().padLeft(2, '0')} • E${episode.toString().padLeft(2, '0')}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        const Spacer(),
                        if (isEditing)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.error,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              'Remove',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const Spacer(),
                    Text(
                      displayTitle,
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.bold,
                        fontSize: isTv ? 15 : 13,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 3,
                        backgroundColor: Colors.white24,
                        valueColor: const AlwaysStoppedAnimation<Color>(AppColors.primary),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(
                          isEditing ? Icons.delete_outline : Icons.play_circle_fill,
                          size: 16,
                          color: isEditing ? AppColors.error : AppColors.primary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          isEditing ? 'Tap to remove' : remainingLabel,
                          style: TextStyle(color: Colors.white70, fontSize: isTv ? 13 : 11),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HubNavigationCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color accentColor;
  final bool autofocus;
  final VoidCallback onTap;

  const _HubNavigationCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accentColor,
    this.autofocus = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      autofocus: autofocus,
      onPressed: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: accentColor, size: 24),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const Icon(Icons.arrow_forward_ios, size: 14, color: AppColors.textTertiary),
          ],
        ),
      ),
    );
  }
}
