import 'package:flutter/material.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/tv_focusable.dart';
import '../../../vod/data/models/tmdb_media_item.dart';
import '../../../vod/data/sources/tmdb_service.dart';
import '../../../vod/logic/stream_playback_launcher.dart';

/// Modal dialog presenting TV series season & episode catalog and launching playback.
class TvSeriesDetailDialog extends StatefulWidget {
  final TmdbMediaItem series;
  final TmdbService? tmdbService;

  const TvSeriesDetailDialog({
    super.key,
    required this.series,
    this.tmdbService,
  });

  static Future<void> show(
    BuildContext context,
    TmdbMediaItem series, {
    TmdbService? tmdbService,
  }) async {
    final request = await showDialog<PlayMediaRequest>(
      context: context,
      builder: (_) => TvSeriesDetailDialog(series: series, tmdbService: tmdbService),
    );

    if (request != null && context.mounted) {
      await StreamPlaybackLauncher.launchRequest(
        context: context,
        request: request,
      );
    }
  }

  @override
  State<TvSeriesDetailDialog> createState() => _TvSeriesDetailDialogState();
}

class _TvSeriesDetailDialogState extends State<TvSeriesDetailDialog> {
  late final TmdbService _tmdb;
  late Future<int> _seasonCountFuture;
  late Future<List<TmdbEpisode>> _episodesFuture;
  int _selectedSeason = 1;

  @override
  void initState() {
    super.initState();
    _tmdb = widget.tmdbService ?? ServiceLocator.instance.tmdbService;
    _seasonCountFuture = _tmdb.getTvShowSeasonCount(widget.series.id);
    _episodesFuture = _tmdb.getTvSeasonEpisodes(widget.series.id, _selectedSeason);
  }

  bool get _isTurkishOrArabicShow => widget.series.isTurkish || widget.series.isArabic;

  void _onPlayEpisode({
    required int season,
    required int episode,
    String? episodeTitle,
  }) {
    if (widget.series.isUpcoming) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.surfaceHighlight,
          content: Text(
            '${widget.series.title} is an upcoming series (${widget.series.releaseDate.isNotEmpty ? widget.series.releaseDate : widget.series.releaseYear}). Streams will be available once aired.',
            style: const TextStyle(color: Colors.white),
          ),
        ),
      );
      return;
    }

    final playTitle = _isTurkishOrArabicShow
        ? widget.series.preferredArabicTitle
        : widget.series.title;

    debugPrint(
      '[TvSeriesDetailDialog] Selecting playback for "$playTitle" S:$season E:$episode '
      '(isTurkish: ${widget.series.isTurkish}, lang: ${widget.series.originalLanguage})',
    );

    Navigator.of(context).pop(
      PlayMediaRequest(
        tmdbId: widget.series.id,
        title: playTitle,
        originalTitle: widget.series.originalTitle,
        isTv: true,
        season: season,
        episode: episode,
        episodeTitle: episodeTitle,
        year: int.tryParse(widget.series.releaseYear),
        isTurkish: widget.series.isTurkish,
        originalLanguage: widget.series.originalLanguage,
        posterUrl: widget.series.backdropUrl ?? widget.series.posterUrl,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final dialogWidth = screenWidth > 640 ? 600.0 : (screenWidth * 0.92);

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
                // Header with Show Info & Close Button
                _buildHeader(context),
                const SizedBox(height: 20),

                // Season Selector
                _buildSeasonSelector(),
                const SizedBox(height: 16),

                // Episodes List for Selected Season
                const Text(
                  'Episodes:',
                  style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.textPrimary, fontSize: 14),
                ),
                const SizedBox(height: 8),
                _buildEpisodeList(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final show = widget.series;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Container(
            width: 100,
            height: 140,
            color: AppColors.surfaceHighlight,
            child: show.posterUrl != null
                ? Image.network(
                    show.posterUrl!,
                    cacheWidth: 300,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Icon(Icons.tv, size: 36, color: AppColors.textSecondary),
                  )
                : const Icon(Icons.tv, size: 36, color: AppColors.textSecondary),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      show.title,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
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
              const SizedBox(height: 6),
              Wrap(
                spacing: 10,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.star, color: Colors.amber, size: 16),
                      const SizedBox(width: 4),
                      Text(
                        show.rating.toStringAsFixed(1),
                        style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                      ),
                    ],
                  ),
                  if (show.releaseYear.isNotEmpty)
                    Text(show.releaseYear, style: const TextStyle(color: AppColors.textSecondary)),
                  if (show.isUpcoming)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.amber.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: Colors.amber),
                      ),
                      child: const Text(
                        'UPCOMING',
                        style: TextStyle(color: Colors.amber, fontSize: 10, fontWeight: FontWeight.bold),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                show.overview,
                style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSeasonSelector() {
    return FutureBuilder<int>(
      future: _seasonCountFuture,
      builder: (context, snapshot) {
        final seasonCount = snapshot.data ?? 1;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Select Season:',
              style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.textPrimary, fontSize: 14),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: List.generate(seasonCount, (idx) {
                  final sNum = idx + 1;
                  final isSelected = sNum == _selectedSeason;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8.0),
                    child: TvFocusable(
                      onPressed: () {
                        if (_selectedSeason != sNum) {
                          setState(() {
                            _selectedSeason = sNum;
                            _episodesFuture = _tmdb.getTvSeasonEpisodes(widget.series.id, sNum);
                          });
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        decoration: BoxDecoration(
                          color: isSelected ? AppColors.primary : AppColors.surfaceHighlight,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Center(
                          child: Text(
                            'Season $sNum',
                            style: TextStyle(
                              color: isSelected ? Colors.white : AppColors.textSecondary,
                              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildEpisodeList() {
    return FutureBuilder<List<TmdbEpisode>>(
      future: _episodesFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(16.0),
              child: CircularProgressIndicator(color: AppColors.primary),
            ),
          );
        }

        if (snapshot.hasError) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Failed to load episodes. Check your connection and retry.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                ),
                const SizedBox(height: 10),
                TvFocusable(
                  autofocus: true,
                  onPressed: () {
                    setState(() {
                      _episodesFuture = _tmdb.getTvSeasonEpisodes(widget.series.id, _selectedSeason);
                    });
                  },
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Text('Retry', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          );
        }

        final episodes = snapshot.data ?? [];
        if (episodes.isEmpty) {
          return TvFocusable(
            autofocus: true,
            onPressed: () => _onPlayEpisode(season: _selectedSeason, episode: 1),
            child: ListTile(
              leading: const Icon(Icons.play_circle_fill, color: AppColors.primary),
              title: Text(
                'Play Season $_selectedSeason • Episode 1',
                style: const TextStyle(color: Colors.white),
              ),
            ),
          );
        }

        return SizedBox(
          height: 240,
          child: ListView.builder(
            itemCount: episodes.length,
            itemBuilder: (context, epIdx) {
              final ep = episodes[epIdx];
              return Padding(
                padding: const EdgeInsets.only(bottom: 6.0),
                child: TvFocusable(
                  autofocus: epIdx == 0,
                  onPressed: () => _onPlayEpisode(
                    season: _selectedSeason,
                    episode: ep.episodeNumber,
                    episodeTitle: ep.name,
                  ),
                  child: ListTile(
                    leading: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceHighlight,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'E${ep.episodeNumber}',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: AppColors.primary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    title: Text(
                      ep.name,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: ep.overview.isNotEmpty
                        ? Text(
                            ep.overview,
                            style: const TextStyle(color: AppColors.textSecondary, fontSize: 11),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          )
                        : null,
                    trailing: const Icon(Icons.play_arrow, color: Colors.white70, size: 20),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}
