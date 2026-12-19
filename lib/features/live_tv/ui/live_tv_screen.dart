import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:nova_iptv/app/tv_navigation_shell.dart';
import 'package:nova_iptv/core/database/app_database.dart';
import 'package:nova_iptv/core/theme/app_colors.dart';
import 'package:nova_iptv/core/widgets/tv_focusable.dart';
import 'package:nova_iptv/features/onboarding/data/sources/xtream_service.dart';
import 'package:nova_iptv/features/onboarding/logic/auth_cubit.dart';
import 'package:nova_iptv/features/player/logic/player_stream_helpers.dart';
import 'package:nova_iptv/features/vod/domain/models/stream_source.dart';
import '../logic/live_tv_cubit.dart';
import '../logic/live_tv_state.dart';

class LiveTvScreen extends StatelessWidget {
  final LiveTvCubit? cubit;

  const LiveTvScreen({super.key, this.cubit});

  @override
  Widget build(BuildContext context) {
    if (cubit != null) {
      return BlocProvider.value(
        value: cubit!,
        child: const _LiveTvView(),
      );
    }
    return BlocProvider(
      create: (_) => LiveTvCubit(),
      child: const _LiveTvView(),
    );
  }
}

class _LiveTvView extends StatefulWidget {
  const _LiveTvView();

  @override
  State<_LiveTvView> createState() => _LiveTvViewState();
}

class _LiveTvViewState extends State<_LiveTvView> with WidgetsBindingObserver {
  Player? _previewPlayer;
  VideoController? _previewController;
  String? _previewUrl;
  bool _isOpeningFullScreen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final active = context.read<LiveTvCubit>().state.activeChannel;
      if (active != null) {
        _openPreview(active.streamUrl);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      unawaited(_disposePreviewPlayer());
    } else if (state == AppLifecycleState.resumed &&
        !_isOpeningFullScreen &&
        mounted &&
        ModalRoute.of(context)?.isCurrent == true) {
      final active = context.read<LiveTvCubit>().state.activeChannel;
      if (active != null) {
        _openPreview(active.streamUrl);
      }
    }
  }

  void _openPreview(String streamUrl) {
    if (!mounted) return;
    final resolvedUrl = XtreamService.resolveStreamUrl(streamUrl, AuthCubit.activeSessionOf(context));
    if (_previewPlayer != null && _previewUrl == resolvedUrl) return;
    if (_previewPlayer == null) {
      try {
        final player = Player(
          configuration: const PlayerConfiguration(title: 'Live TV Preview'),
        );
        final controller = VideoController(
          player,
          configuration: const VideoControllerConfiguration(enableHardwareAcceleration: true),
        );
        setState(() {
          _previewPlayer = player;
          _previewController = controller;
        });
      } catch (e) {
        debugPrint('[LiveTvScreen] Preview player unavailable: $e');
        return;
      }
    }
    _previewUrl = resolvedUrl;
    _previewPlayer?.open(
      Media(resolvedUrl, httpHeaders: buildPlaybackHeaders(null, resolvedUrl)),
    );
  }

  Future<void> _disposePreviewPlayer() async {
    final player = _previewPlayer;
    _previewUrl = null;
    if (player == null) return;
    if (mounted) {
      setState(() {
        _previewPlayer = null;
        _previewController = null;
      });
    } else {
      _previewPlayer = null;
      _previewController = null;
    }
    await player.dispose();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_previewPlayer?.dispose());
    _previewPlayer = null;
    _previewController = null;
    _previewUrl = null;
    super.dispose();
  }

  Future<void> _openFullScreen(
    BuildContext context,
    StreamEntry channel,
    List<StreamEntry> channelList,
  ) async {
    if (_isOpeningFullScreen) return;
    _isOpeningFullScreen = true;
    final cubit = context.read<LiveTvCubit>();
    try {
      await _disposePreviewPlayer();
      if (!context.mounted) return;
      final resolvedUrl = XtreamService.resolveStreamUrl(channel.streamUrl, AuthCubit.activeSessionOf(context));
      final hlsBackup = XtreamService.hlsBackupForLiveUrl(resolvedUrl);
      await context.push(
        '/player',
        extra: {
          'streamId': channel.id,
          'streamUrl': resolvedUrl,
          'title': channel.title,
          'categoryName': channel.categoryName,
          'isLive': true,
          if (hlsBackup != null)
            'backupSources': [
              StreamSource(url: hlsBackup, serverName: 'Xtream HLS', quality: 'HD'),
            ],
          'channelList': channelList,
          'channelIndex': channelList.indexOf(channel),
        },
      );
      if (mounted) {
        final active = cubit.state.activeChannel;
        if (active != null) {
          _openPreview(active.streamUrl);
        }
      }
    } finally {
      _isOpeningFullScreen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<LiveTvCubit, LiveTvState>(
      listenWhen: (previous, current) =>
          previous.activeChannel?.id != current.activeChannel?.id,
      listener: (context, state) {
        if (state.activeChannel != null) {
          _openPreview(state.activeChannel!.streamUrl);
        } else {
          unawaited(_disposePreviewPlayer());
        }
      },
      builder: (context, state) {
        final cubit = context.read<LiveTvCubit>();
        final inTvShell = TvShellScope.isActiveOf(context);

        final bodyContent = state.isLoading && state.categories.isEmpty
            ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
            : state.errorMessage != null && state.categories.isEmpty
                ? _LiveTvErrorView(
                    message: state.errorMessage!,
                    onRetry: cubit.loadCategories,
                  )
                : state.categories.isEmpty
                    ? _EmptyLiveTvView(onReload: cubit.loadCategories)
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          final isCompact = constraints.maxWidth < 650;
                          if (isCompact) {
                            return _buildMobileLayout(context, state, cubit);
                          }
                          return _buildDesktopLayout(context, constraints.maxWidth, state, cubit);
                        },
                      );

        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: inTvShell
              ? null
              : AppBar(
                  title: const Text('Live TV Hub'),
                  leading: const TvBackButton(),
                ),
          body: inTvShell
              ? SafeArea(
                  left: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 20, 32, 20),
                    child: bodyContent,
                  ),
                )
              : bodyContent,
        );
      },
    );
  }

  Widget _buildPreviewViewport(
    LiveTvState state, {
    double borderRadius = 0,
    Widget? bottomOverlay,
  }) {
    final controller = _previewController;
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Container(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (controller != null)
              Video(
                controller: controller,
                controls: NoVideoControls,
              )
            else
              const Center(
                child: Icon(Icons.live_tv, color: Colors.white24, size: 48),
              ),
            Positioned(
              top: borderRadius > 0 ? 12 : 8,
              right: borderRadius > 0 ? 12 : 8,
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: borderRadius > 0 ? 10 : 8,
                  vertical: borderRadius > 0 ? 4 : 3,
                ),
                decoration: BoxDecoration(
                  color: AppColors.secondary,
                  borderRadius: BorderRadius.circular(borderRadius > 0 ? 6 : 4),
                ),
                child: Text(
                  'PREVIEW',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: borderRadius > 0 ? 11 : 10,
                  ),
                ),
              ),
            ),
            ?bottomOverlay,
          ],
        ),
      ),
    );
  }

  Widget _buildFullScreenButton(BuildContext context, LiveTvState state, {bool compact = false}) {
    return TvFocusable(
      onPressed: () => _openFullScreen(context, state.activeChannel!, state.channels),
      child: Padding(
        padding: compact
            ? const EdgeInsets.symmetric(horizontal: 8, vertical: 4)
            : const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.fullscreen, color: Colors.white, size: compact ? 18 : 22),
            SizedBox(width: compact ? 4 : 6),
            Text(
              'Full Screen',
              style: TextStyle(
                color: Colors.white,
                fontSize: compact ? 12 : 14,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileLayout(BuildContext context, LiveTvState state, LiveTvCubit cubit) {
    return Column(
      children: [
        AspectRatio(
          aspectRatio: 16 / 9,
          child: _buildPreviewViewport(
            state,
            bottomOverlay: state.activeChannel == null
                ? null
                : Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [Colors.transparent, Colors.black87],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              state.activeChannel!.title,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          _buildFullScreenButton(context, state, compact: true),
                        ],
                      ),
                    ),
                  ),
          ),
        ),

        // Categories Horizontal Bar
        Container(
          height: 56,
          color: AppColors.surface,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            itemCount: state.categories.length,
            itemBuilder: (context, index) {
              final cat = state.categories[index];
              final isSelected = cat == state.selectedCategory;
              return Padding(
                padding: const EdgeInsets.only(right: 8.0),
                child: TvFocusable(
                  onPressed: () => cubit.selectCategory(cat),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: isSelected ? AppColors.primary : AppColors.surfaceHighlight,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Center(
                      child: Text(
                        cat,
                        style: TextStyle(
                          color: isSelected ? Colors.white : AppColors.textPrimary,
                          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),

        // Channels List
        Expanded(
          child: _buildChannelListView(context, state, cubit),
        ),
      ],
    );
  }

  Widget _buildDesktopLayout(
    BuildContext context,
    double maxWidth,
    LiveTvState state,
    LiveTvCubit cubit,
  ) {
    final catWidth = maxWidth >= 950 ? 220.0 : 160.0;
    final channelWidth = maxWidth >= 950 ? 300.0 : 230.0;

    return Row(
      children: [
        // Left Pane: Categories List
        SizedBox(
          width: catWidth,
          child: Container(
            decoration: const BoxDecoration(
              color: AppColors.surface,
              border: Border(right: BorderSide(color: Colors.white10)),
            ),
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              itemCount: state.categories.length,
              itemBuilder: (context, index) {
                final cat = state.categories[index];
                final isSelected = cat == state.selectedCategory;

                return TvFocusable(
                  onPressed: () => cubit.selectCategory(cat),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    color: isSelected ? AppColors.surfaceHighlight : Colors.transparent,
                    child: Text(
                      cat,
                      style: TextStyle(
                        color: isSelected ? AppColors.primary : AppColors.textPrimary,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                        fontSize: 15,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                );
              },
            ),
          ),
        ),

        // Middle Pane: Channels List
        SizedBox(
          width: channelWidth,
          child: Container(
            decoration: const BoxDecoration(
              border: Border(right: BorderSide(color: Colors.white10)),
            ),
            child: _buildChannelListView(context, state, cubit),
          ),
        ),

        // Right Pane: Live Video Preview (Expanded)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _buildPreviewViewport(state, borderRadius: 16),
                ),
                const SizedBox(height: 16),

                // Channel Details & Full Screen Action
                if (state.activeChannel != null) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              state.activeChannel!.title,
                              style: const TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              state.activeChannel!.categoryName,
                              style: const TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 13,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      _buildFullScreenButton(context, state),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildChannelListView(BuildContext context, LiveTvState state, LiveTvCubit cubit) {
    if (state.isLoading) {
      return const Center(child: CircularProgressIndicator(color: AppColors.primary));
    }
    if (state.errorMessage != null) {
      return _LiveTvErrorView(
        message: state.errorMessage!,
        onRetry: () => cubit.selectCategory(state.selectedCategory),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: state.channels.length,
      itemBuilder: (context, index) {
        final channel = state.channels[index];
        final isPlaying = state.activeChannel?.id == channel.id;

        return Padding(
          padding: const EdgeInsets.only(bottom: 8.0),
          child: Row(
            children: [
              Expanded(
                child: TvFocusable(
                  autofocus: index == 0,
                  onPressed: () {
                    if (state.activeChannel?.id == channel.id) {
                      _openFullScreen(context, channel, state.channels);
                    } else {
                      cubit.selectChannel(channel);
                    }
                  },
                  onLongPress: () => cubit.toggleFavorite(channel),
                  child: ListTile(
                    leading: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceHighlight,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: (channel.logoUrl != null && channel.logoUrl!.isNotEmpty)
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.network(
                                channel.logoUrl!,
                                cacheWidth: 96,
                                fit: BoxFit.contain,
                                errorBuilder: (_, _, _) => const Icon(
                                  Icons.tv,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            )
                          : const Icon(Icons.tv, color: AppColors.textSecondary),
                    ),
                    title: Text(
                      channel.title,
                      style: TextStyle(
                        color: isPlaying ? AppColors.primary : AppColors.textPrimary,
                        fontWeight: isPlaying ? FontWeight.bold : FontWeight.normal,
                        fontSize: MediaQuery.sizeOf(context).width >= 840 ? 15 : 14,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              TvFocusable(
                borderRadius: BorderRadius.circular(20),
                padding: const EdgeInsets.all(10),
                onPressed: () => cubit.toggleFavorite(channel),
                child: Icon(
                  channel.isFavorite ? Icons.star : Icons.star_border,
                  color: channel.isFavorite ? Colors.amber : AppColors.textSecondary,
                  size: 20,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _LiveTvErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _LiveTvErrorView({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 52, color: AppColors.error),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textPrimary, fontSize: 15),
            ),
            const SizedBox(height: 16),
            TvFocusable(
              autofocus: true,
              onPressed: onRetry,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                child: Text(
                  'Retry',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyLiveTvView extends StatelessWidget {
  final VoidCallback onReload;

  const _EmptyLiveTvView({required this.onReload});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.tv_off, size: 64, color: AppColors.textSecondary),
          const SizedBox(height: 16),
          const Text(
            'No Live TV Channels Loaded',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Connect an Xtream playlist or launch the Free Demo mode.',
            style: TextStyle(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 20),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              TvFocusable(
                autofocus: true,
                onPressed: onReload,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  child: Text(
                    'Retry',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              TvFocusable(
                onPressed: () => context.push('/connect'),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  child: Text(
                    'Go to Connect Screen',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
