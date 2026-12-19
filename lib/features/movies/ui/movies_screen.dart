import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:nova_iptv/app/tv_navigation_shell.dart';
import 'package:nova_iptv/core/database/app_database.dart';
import 'package:nova_iptv/core/di/service_locator.dart';
import 'package:nova_iptv/core/models/parsed_stream_item.dart';
import 'package:nova_iptv/core/theme/app_colors.dart';
import 'package:nova_iptv/core/widgets/tv_focusable.dart';
import 'package:nova_iptv/features/onboarding/data/sources/xtream_service.dart';
import 'package:nova_iptv/features/onboarding/domain/models/playlist_source.dart';
import 'package:nova_iptv/features/onboarding/logic/auth_cubit.dart';
import 'package:nova_iptv/features/vod/data/models/tmdb_media_item.dart';
import '../logic/movies_cubit.dart';
import '../logic/movies_state.dart';
import 'widgets/media_catalog_card.dart';
import 'widgets/movie_detail_dialog.dart';
import 'widgets/tv_series_detail_dialog.dart';

class MoviesScreen extends StatelessWidget {
  final MoviesCubit? cubit;
  final XtreamService? xtreamService;
  final String? initialTabParam;

  const MoviesScreen({
    super.key,
    this.cubit,
    this.xtreamService,
    this.initialTabParam,
  });

  @override
  Widget build(BuildContext context) {
    if (cubit != null) {
      return BlocProvider.value(
        value: cubit!,
        child: _MoviesView(xtreamService: xtreamService),
      );
    }
    final activeSource = AuthCubit.activeSessionOf(context);
    final isCustomPlaylist = activeSource != null && activeSource.type != PlaylistType.freeDemo;
    final wantsFree = initialTabParam == 'free';
    final wantsSeries = initialTabParam == 'series';
    final initialTab = (isCustomPlaylist && !wantsFree)
        ? MoviesTab.iptv
        : (wantsSeries ? MoviesTab.tvSeries : MoviesTab.movies);
    final initialIptvType = (isCustomPlaylist && !wantsFree && wantsSeries) ? StreamType.series : StreamType.movie;
    return BlocProvider(
      create: (_) => MoviesCubit(
        initialTab: initialTab,
        initialIptvContentType: initialIptvType,
      ),
      child: _MoviesView(xtreamService: xtreamService),
    );
  }
}

class _MoviesView extends StatefulWidget {
  final XtreamService? xtreamService;

  const _MoviesView({this.xtreamService});

  @override
  State<_MoviesView> createState() => _MoviesViewState();
}

class _MoviesViewState extends State<_MoviesView> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _onMediaSelected(BuildContext context, TmdbMediaItem item) {
    if (item.isMovie) {
      MovieDetailDialog.show(context, item);
    } else {
      TvSeriesDetailDialog.show(context, item);
    }
  }

  void _onIptvItemSelected(BuildContext context, StreamEntry entry) {
    if (entry.streamType == StreamType.series.name) {
      showDialog(
        context: context,
        builder: (_) => _XtreamSeriesDialog(
          series: entry,
          session: AuthCubit.activeSessionOf(context),
          xtreamService: widget.xtreamService,
        ),
      );
      return;
    }
    _showIptvMovieDetail(context, entry);
  }

  void _showIptvMovieDetail(BuildContext context, StreamEntry movie) {
    final session = AuthCubit.activeSessionOf(context);
    showDialog(
      context: context,
      builder: (dialogCtx) {
        final screenWidth = MediaQuery.sizeOf(dialogCtx).width;
        final dialogWidth = screenWidth > 600 ? 520.0 : (screenWidth * 0.92);

        return Dialog(
          backgroundColor: AppColors.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: SizedBox(
            width: dialogWidth,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            movie.title,
                            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                          ),
                        ),
                        TvFocusable(
                          borderRadius: BorderRadius.circular(18),
                          padding: const EdgeInsets.all(6),
                          onPressed: () => Navigator.of(dialogCtx).pop(),
                          child: const Icon(Icons.close, color: AppColors.textSecondary, size: 20),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(movie.categoryName, style: const TextStyle(color: AppColors.primary, fontSize: 13)),
                    const SizedBox(height: 20),
                    TvFocusable(
                      autofocus: true,
                      onPressed: () {
                        final resolvedUrl = XtreamService.resolveStreamUrl(movie.streamUrl, session);
                        Navigator.of(dialogCtx).pop();
                        context.push(
                          '/player',
                          extra: {
                            'streamId': movie.id,
                            'streamUrl': resolvedUrl,
                            'title': movie.title,
                            'categoryName': movie.categoryName,
                            'isLive': false,
                            'posterUrl': movie.logoUrl,
                          },
                        );
                      },
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.play_arrow, color: Colors.white),
                            SizedBox(width: 6),
                            Text('Play Movie', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final inTvShell = TvShellScope.isActiveOf(context);
    final isTvWide = MediaQuery.sizeOf(context).width >= 840;
    final activeSource = AuthCubit.activeSessionOf(context);
    final isCustomPlaylist =
        activeSource != null && activeSource.type != PlaylistType.freeDemo;

    return BlocBuilder<MoviesCubit, MoviesState>(
      builder: (context, state) {
        final cubit = context.read<MoviesCubit>();
        final isIptvTab = state.selectedTab == MoviesTab.iptv;
        final showIptvOption = isCustomPlaylist || isIptvTab;

        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: inTvShell
              ? null
              : AppBar(
                  title: const Text('Cinema & TV Series'),
                  leading: const TvBackButton(),
                ),
          body: SafeArea(
            top: inTvShell,
            left: false,
            child: Padding(
              padding: isTvWide
                  ? const EdgeInsets.fromLTRB(24, 20, 40, 16)
                  : const EdgeInsets.symmetric(horizontal: 20.0),
              child: isTvWide
                  ? Column(
                      children: [
                        Row(
                          children: [
                            if (inTvShell && isIptvTab) ...[
                              Text(
                                state.iptvContentType == StreamType.series ? 'Series' : 'Movies',
                                style: const TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              const Spacer(),
                              SizedBox(
                                width: 320,
                                child: _buildSearchField(state, cubit, isIptvTab),
                              ),
                            ] else ...[
                              Expanded(
                                child: _buildSourceTabs(
                                  state,
                                  cubit,
                                  includeIptvTab: !inTvShell && showIptvOption,
                                ),
                              ),
                              const SizedBox(width: 14),
                              SizedBox(
                                width: inTvShell ? 300 : 260,
                                child: _buildSearchField(state, cubit, isIptvTab),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 14),
                        Expanded(
                          child: isIptvTab
                              ? Row(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    _buildTvIptvCategoryPane(
                                      state,
                                      cubit,
                                      showTypeToggle: !inTvShell,
                                    ),
                                    const SizedBox(width: 16),
                                    Expanded(child: _buildGridContent(state, cubit, isIptvTab)),
                                  ],
                                )
                              : _buildGridContent(state, cubit, isIptvTab),
                        ),
                      ],
                    )
                  : Column(
                      children: [
                        if (showIptvOption) ...[
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8.0),
                            child: Row(
                              children: [
                                Expanded(
                                  child: _TabButton(
                                    title: '📂 My IPTV',
                                    isSelected: isIptvTab,
                                    onTap: () => cubit.selectTab(MoviesTab.iptv),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _TabButton(
                                    title: '🎬 Free Cinema',
                                    isSelected: !isIptvTab,
                                    onTap: () {
                                      if (isIptvTab) cubit.selectTab(MoviesTab.movies);
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (!isIptvTab)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4.0),
                              child: _buildSourceTabs(
                                state,
                                cubit,
                                includeIptvTab: false,
                              ),
                            ),
                        ] else
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8.0),
                            child: _buildSourceTabs(
                              state,
                              cubit,
                              includeIptvTab: false,
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8.0),
                          child: _buildSearchField(state, cubit, isIptvTab),
                        ),
                        if (isIptvTab) ...[
                          _buildIptvTypeToggle(state, cubit),
                          if (state.searchQuery.isEmpty && state.iptvCategories.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            SizedBox(
                              height: 36,
                              child: ListView.builder(
                                scrollDirection: Axis.horizontal,
                                itemCount: state.iptvCategories.length + 1,
                                itemBuilder: (context, idx) {
                                  final cat = idx == 0 ? '' : state.iptvCategories[idx - 1];
                                  final label = idx == 0 ? 'All' : cat;
                                  final isSelected = state.selectedIptvCategory == cat;
                                  return Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: TvFocusable(
                                      borderRadius: BorderRadius.circular(16),
                                      color: isSelected ? AppColors.primary : AppColors.surface,
                                      focusedColor: AppColors.primary.withValues(alpha: 0.8),
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                      onPressed: () => cubit.selectIptvCategory(cat),
                                      child: Center(
                                        child: Text(
                                          label,
                                          style: TextStyle(
                                            color: isSelected ? Colors.white : AppColors.textSecondary,
                                            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                          const SizedBox(height: 4),
                        ],
                        Expanded(child: _buildGridContent(state, cubit, isIptvTab)),
                      ],
                    ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSourceTabs(
    MoviesState state,
    MoviesCubit cubit, {
    bool includeIptvTab = true,
  }) {
    return Row(
      children: [
        Expanded(
          child: _TabButton(
            title: '🔥 Movies',
            isSelected: state.selectedTab == MoviesTab.movies,
            onTap: () => cubit.selectTab(MoviesTab.movies),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: _TabButton(
            title: '📺 TV Series',
            isSelected: state.selectedTab == MoviesTab.tvSeries,
            onTap: () => cubit.selectTab(MoviesTab.tvSeries),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: _TabButton(
            title: '🇹🇷 مسلسلات تركية',
            isSelected: state.selectedTab == MoviesTab.turkishDrama,
            onTap: () => cubit.selectTab(MoviesTab.turkishDrama),
          ),
        ),
        if (includeIptvTab) ...[
          const SizedBox(width: 6),
          Expanded(
            child: _TabButton(
              title: '📂 IPTV Library',
              isSelected: state.selectedTab == MoviesTab.iptv,
              onTap: () => cubit.selectTab(MoviesTab.iptv),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildIptvTypeToggle(MoviesState state, MoviesCubit cubit) {
    return Row(
      children: [
        Expanded(
          child: _TabButton(
            title: '🎬 IPTV Movies',
            isSelected: state.iptvContentType == StreamType.movie,
            onTap: () => cubit.selectIptvContentType(StreamType.movie),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _TabButton(
            title: '📺 IPTV Series',
            isSelected: state.iptvContentType == StreamType.series,
            onTap: () => cubit.selectIptvContentType(StreamType.series),
          ),
        ),
      ],
    );
  }

  Widget _buildSearchField(MoviesState state, MoviesCubit cubit, bool isIptvTab) {
    return TvTextField(
      controller: _searchController,
      hintText: isIptvTab
          ? (state.iptvContentType == StreamType.series ? 'Search IPTV series...' : 'Search IPTV movies...')
          : 'Search movies & TV series...',
      prefixIcon: const Icon(Icons.search, color: AppColors.textSecondary),
      suffixIcon: state.searchQuery.isNotEmpty
          ? TvFocusable(
              borderRadius: BorderRadius.circular(18),
              padding: const EdgeInsets.all(6),
              onPressed: () {
                _searchController.clear();
                cubit.clearSearch();
              },
              child: const Icon(Icons.clear, color: AppColors.textSecondary, size: 20),
            )
          : null,
      onChanged: (val) => cubit.onSearchChanged(val),
      onSubmitted: () => cubit.executeSearch(_searchController.text),
    );
  }

  Widget _buildTvIptvCategoryPane(
    MoviesState state,
    MoviesCubit cubit, {
    required bool showTypeToggle,
  }) {
    return SizedBox(
      width: 250,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white10),
        ),
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showTypeToggle) ...[
              _buildIptvTypeToggle(state, cubit),
              const SizedBox(height: 10),
            ],
            if (state.searchQuery.isEmpty && state.iptvCategories.isNotEmpty)
              Expanded(
                child: ListView.builder(
                  itemCount: state.iptvCategories.length + 1,
                  itemBuilder: (context, idx) {
                    final cat = idx == 0 ? '' : state.iptvCategories[idx - 1];
                    final label = idx == 0 ? 'All' : cat;
                    final isSelected = state.selectedIptvCategory == cat;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: TvFocusable(
                        borderRadius: BorderRadius.circular(10),
                        color: isSelected ? AppColors.primary : Colors.transparent,
                        focusedColor: AppColors.surfaceHighlight,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        onPressed: () => cubit.selectIptvCategory(cat),
                        child: Text(
                          label,
                          style: TextStyle(
                            color: isSelected ? Colors.white : AppColors.textSecondary,
                            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                            fontSize: 14,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildGridContent(MoviesState state, MoviesCubit cubit, bool isIptvTab) {
    if (state.isLoading) {
      return const Center(child: CircularProgressIndicator(color: AppColors.primary));
    }
    if (state.errorMessage != null) {
      return _buildStatusRetry(
        icon: Icons.error_outline,
        iconColor: AppColors.error,
        message: state.errorMessage!,
        onRetry: () => state.searchQuery.isNotEmpty ? cubit.executeSearch(state.searchQuery) : cubit.loadCurrentTab(),
      );
    }
    if (isIptvTab) {
      if (state.iptvMovies.isEmpty) {
        return Center(
          child: Text(
            state.searchQuery.isNotEmpty
                ? 'No results found matching "${state.searchQuery}".'
                : 'No ${state.iptvContentType == StreamType.series ? 'series' : 'movies'} found in your IPTV playlist.\nConnect a playlist or browse Trending titles above.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 15),
          ),
        );
      }
      return _buildResponsiveGrid(
        itemCount: state.iptvMovies.length,
        onLoadMore: state.hasMoreIptv ? cubit.loadMoreIptv : null,
        itemBuilder: (context, index) {
          final movie = state.iptvMovies[index];
          return MediaCatalogCard.iptv(
            stream: movie,
            autofocus: index == 0,
            onPressed: () => _onIptvItemSelected(context, movie),
          );
        },
      );
    }
    if (state.currentTmdbItems.isEmpty) {
      return _buildStatusRetry(
        icon: Icons.movie_filter_outlined,
        iconColor: AppColors.textSecondary,
        message: state.searchQuery.isNotEmpty
            ? 'No titles found matching "${state.searchQuery}".'
            : 'No trending titles available right now.',
        onRetry: cubit.loadCurrentTab,
      );
    }
    return _buildResponsiveGrid(
      itemCount: state.currentTmdbItems.length,
      itemBuilder: (context, index) {
        final item = state.currentTmdbItems[index];
        return MediaCatalogCard.tmdb(
          item: item,
          autofocus: index == 0,
          onPressed: () => _onMediaSelected(context, item),
        );
      },
    );
  }

  static int _calculateGridColumns(double width) {
    if (width >= 1200) return 6;
    if (width >= 900) return 5;
    if (width >= 650) return 4;
    if (width >= 420) return 3;
    return 2;
  }

  Widget _buildStatusRetry({
    required IconData icon,
    required Color iconColor,
    required String message,
    required VoidCallback onRetry,
  }) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: iconColor),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 14),
          ),
          const SizedBox(height: 16),
          TvFocusable(
            autofocus: true,
            onPressed: onRetry,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.refresh, color: Colors.white, size: 18),
                  SizedBox(width: 6),
                  Text('Retry', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResponsiveGrid({
    required int itemCount,
    required IndexedWidgetBuilder itemBuilder,
    VoidCallback? onLoadMore,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final grid = ScrollConfiguration(
          behavior: const ScrollBehavior().copyWith(scrollbars: false),
          child: GridView.builder(
            padding: const EdgeInsets.symmetric(vertical: 12),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: _calculateGridColumns(constraints.maxWidth),
              childAspectRatio: 0.65,
              crossAxisSpacing: 14,
              mainAxisSpacing: 14,
            ),
            itemCount: itemCount,
            itemBuilder: itemBuilder,
          ),
        );
        if (onLoadMore == null) return grid;
        return NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (notification.metrics.pixels >= notification.metrics.maxScrollExtent - 300) {
              onLoadMore();
            }
            return false;
          },
          child: grid,
        );
      },
    );
  }
}

class _TabButton extends StatelessWidget {
  final String title;
  final bool isSelected;
  final VoidCallback onTap;

  const _TabButton({
    required this.title,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      onPressed: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primary : AppColors.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: isSelected ? AppColors.primary : Colors.white12),
        ),
        child: Center(
          child: Text(
            title,
            style: TextStyle(
              fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
              color: isSelected ? Colors.white : AppColors.textSecondary,
              fontSize: 12,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }
}

class _XtreamSeriesDialog extends StatefulWidget {
  final StreamEntry series;
  final PlaylistSource? session;
  final XtreamService? xtreamService;

  const _XtreamSeriesDialog({
    required this.series,
    required this.session,
    this.xtreamService,
  });

  @override
  State<_XtreamSeriesDialog> createState() => _XtreamSeriesDialogState();
}

class _XtreamSeriesDialogState extends State<_XtreamSeriesDialog> {
  Future<Map<int, List<XtreamEpisode>>>? _seasonsFuture;
  int? _selectedSeason;

  @override
  void initState() {
    super.initState();
    _loadSeasons();
  }

  void _loadSeasons() {
    final session = widget.session;
    final seriesId = XtreamService.extractSeriesId(
      streamUrl: widget.series.streamUrl,
      entryId: widget.series.id,
    );
    final service = widget.xtreamService ??
        (ServiceLocator.instance.isInitialized ? ServiceLocator.instance.xtreamService : null);
    if (session != null &&
        session.type == PlaylistType.xtream &&
        session.serverUrl != null &&
        session.username != null &&
        session.password != null &&
        seriesId != null &&
        service != null) {
      _seasonsFuture = service.getSeriesInfo(
        serverUrl: session.serverUrl!,
        username: session.username!,
        password: session.password!,
        seriesId: seriesId,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final dialogWidth = screenWidth > 680 ? 580.0 : (screenWidth * 0.92);

    return Dialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: SizedBox(
        width: dialogWidth,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.series.title,
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    TvFocusable(
                      borderRadius: BorderRadius.circular(18),
                      padding: const EdgeInsets.all(6),
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Icon(Icons.close, color: AppColors.textSecondary, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_seasonsFuture == null)
                  const Text(
                    'Connect an Xtream account to browse episodes for this series.',
                    style: TextStyle(color: AppColors.textSecondary),
                  )
                else
                  FutureBuilder<Map<int, List<XtreamEpisode>>>(
                    future: _seasonsFuture,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 28),
                          child: Center(child: CircularProgressIndicator(color: AppColors.primary)),
                        );
                      }
                      if (snapshot.hasError) {
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Failed to load episodes: ${snapshot.error}',
                              style: const TextStyle(color: AppColors.error),
                            ),
                            const SizedBox(height: 12),
                            TvFocusable(
                              autofocus: true,
                              onPressed: () => setState(_loadSeasons),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                child: Text(
                                  'Retry',
                                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                          ],
                        );
                      }
                    final seasons = snapshot.data ?? const {};
                    if (seasons.isEmpty) {
                      return const Text('No episodes available for this series.',
                          style: TextStyle(color: AppColors.textSecondary));
                    }
                    final activeSeason = seasons.containsKey(_selectedSeason)
                        ? _selectedSeason!
                        : seasons.keys.first;
                    final episodes = seasons[activeSeason] ?? const [];

                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          height: 36,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: seasons.keys.map((s) {
                              final selected = s == activeSeason;
                              return Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: TvFocusable(
                                  borderRadius: BorderRadius.circular(16),
                                  color: selected ? AppColors.primary : AppColors.surfaceHighlight,
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                  onPressed: () => setState(() => _selectedSeason = s),
                                  child: Text(
                                    'Season $s',
                                    style: TextStyle(
                                      color: selected ? Colors.white : AppColors.textSecondary,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 280),
                          child: ListView.builder(
                            shrinkWrap: true,
                            itemCount: episodes.length,
                            itemBuilder: (context, idx) {
                              final ep = episodes[idx];
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: TvFocusable(
                                  autofocus: idx == 0,
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  onPressed: () {
                                    final resolvedUrl = XtreamService.resolveStreamUrl(ep.streamUrl, widget.session);
                                    Navigator.of(context).pop();
                                    context.push(
                                      '/player',
                                      extra: {
                                        'streamId': '${widget.series.id}_s${activeSeason}_e${ep.episodeNum}_ep_${ep.id}',
                                        'streamUrl': resolvedUrl,
                                        'title': widget.series.title,
                                        'episodeTitle':
                                            'S${activeSeason.toString().padLeft(2, '0')}E${ep.episodeNum.toString().padLeft(2, '0')} • ${ep.title}',
                                        'season': activeSeason,
                                        'episode': ep.episodeNum,
                                        'categoryName': widget.series.categoryName,
                                        'isLive': false,
                                        'posterUrl': widget.series.logoUrl,
                                      },
                                    );
                                  },
                                  child: Row(
                                    children: [
                                      const Icon(Icons.play_circle_outline, color: AppColors.primary, size: 20),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          'E${ep.episodeNum.toString().padLeft(2, '0')} • ${ep.title}',
                                          style: const TextStyle(color: AppColors.textPrimary, fontSize: 13),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    );
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
