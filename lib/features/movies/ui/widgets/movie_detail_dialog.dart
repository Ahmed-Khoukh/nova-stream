import 'package:flutter/material.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/tv_focusable.dart';
import '../../../vod/data/models/tmdb_media_item.dart';
import '../../../vod/logic/stream_playback_launcher.dart';

/// Modal dialog presenting detailed movie metadata and launching hardware playback.
class MovieDetailDialog extends StatefulWidget {
  final TmdbMediaItem movie;

  const MovieDetailDialog({super.key, required this.movie});

  static Future<void> show(BuildContext context, TmdbMediaItem movie) async {
    final request = await showDialog<PlayMediaRequest>(
      context: context,
      builder: (_) => MovieDetailDialog(movie: movie),
    );

    if (request != null && context.mounted) {
      await StreamPlaybackLauncher.launchRequest(
        context: context,
        request: request,
      );
    }
  }

  @override
  State<MovieDetailDialog> createState() => _MovieDetailDialogState();
}

class _MovieDetailDialogState extends State<MovieDetailDialog> {
  late TmdbMediaItem _currentMovie;

  @override
  void initState() {
    super.initState();
    _currentMovie = widget.movie;
    _fetchDetails();
  }

  Future<void> _fetchDetails() async {
    if (ServiceLocator.instance.isInitialized) {
      final details = await ServiceLocator.instance.tmdbService.getMediaDetails(widget.movie.id, isTv: false);
      if (mounted) {
        setState(() {
          _currentMovie = _currentMovie.copyWith(
            runtimeMinutes: details.runtime,
            status: details.status,
            digitalReleaseDate: details.digitalReleaseDate,
            originalLanguage: details.originalLanguage ?? _currentMovie.originalLanguage,
          );
        });
      }
    }
  }

  void _onPlayPressed(BuildContext context) {
    if (_currentMovie.isUpcoming) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.surfaceHighlight,
          content: Text(
            '${_currentMovie.title} is an upcoming title (${_currentMovie.releaseDate.isNotEmpty ? _currentMovie.releaseDate : _currentMovie.releaseYear}). Streams will be available once released in cinemas.',
            style: const TextStyle(color: Colors.white),
          ),
        ),
      );
      return;
    }
    Navigator.of(context).pop(
      PlayMediaRequest(
        tmdbId: _currentMovie.id,
        title: _currentMovie.title,
        originalTitle: _currentMovie.originalTitle,
        isTv: false,
        year: int.tryParse(_currentMovie.releaseYear),
        expectedDurationMinutes: _currentMovie.runtimeMinutes,
        isShortFilm: _currentMovie.isShortFilm,
        isTurkish: _currentMovie.isTurkish,
        originalLanguage: _currentMovie.originalLanguage,
        posterUrl: _currentMovie.backdropUrl ?? _currentMovie.posterUrl,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isCompact = screenWidth < 550;
    final dialogWidth = screenWidth > 640 ? 580.0 : (screenWidth * 0.92);

    return Dialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: SizedBox(
        width: dialogWidth,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: isCompact ? _buildCompactLayout(context) : _buildWideLayout(context),
          ),
        ),
      ),
    );
  }

  Widget _buildCloseButton(BuildContext context) {
    return TvFocusable(
      borderRadius: BorderRadius.circular(18),
      padding: const EdgeInsets.all(6),
      onPressed: () => Navigator.of(context).pop(),
      child: const Icon(Icons.close, color: AppColors.textSecondary, size: 20),
    );
  }

  Widget _buildPoster(double width, double height, double iconSize) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: width,
        height: height,
        color: AppColors.surfaceHighlight,
        child: _currentMovie.posterUrl != null
            ? Image.network(
                _currentMovie.posterUrl!,
                cacheWidth: 300,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Icon(Icons.movie, size: iconSize, color: AppColors.textSecondary),
              )
            : Icon(Icons.movie, size: iconSize, color: AppColors.textSecondary),
      ),
    );
  }

  Widget _buildPlayButton(BuildContext context, {required EdgeInsets padding, required MainAxisAlignment alignment}) {
    return TvFocusable(
      autofocus: true,
      onPressed: () => _onPlayPressed(context),
      child: Padding(
        padding: padding,
        child: Row(
          mainAxisAlignment: alignment,
          mainAxisSize: alignment == MainAxisAlignment.center ? MainAxisSize.max : MainAxisSize.min,
          children: [
            Icon(
              _currentMovie.isUpcoming ? Icons.calendar_month : Icons.play_circle_fill,
              color: Colors.white,
              size: 20,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                _currentMovie.isUpcoming
                    ? (_currentMovie.releaseYear.isNotEmpty ? 'Upcoming (${_currentMovie.releaseYear})' : 'Upcoming')
                    : 'Watch Free (1080p)',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOverviewSection() {
    if (_currentMovie.overview.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(
        _currentMovie.overview,
        style: const TextStyle(color: AppColors.textSecondary, fontSize: 13, height: 1.4),
        maxLines: 4,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  Widget _buildCompactLayout(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(alignment: Alignment.centerRight, child: _buildCloseButton(context)),
        Center(child: _buildPoster(130, 190, 40)),
        const SizedBox(height: 16),
        Text(
          _currentMovie.title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        _buildMetaRow(),
        _buildOverviewSection(),
        const SizedBox(height: 20),
        _buildPlayButton(
          context,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          alignment: MainAxisAlignment.center,
        ),
      ],
    );
  }

  Widget _buildWideLayout(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildPoster(150, 220, 48),
        const SizedBox(width: 18),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      _currentMovie.title,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                    ),
                  ),
                  _buildCloseButton(context),
                ],
              ),
              const SizedBox(height: 8),
              _buildMetaRow(),
              _buildOverviewSection(),
              const SizedBox(height: 20),
              _buildPlayButton(
                context,
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                alignment: MainAxisAlignment.start,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMetaRow() {
    return Wrap(
      spacing: 10,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.star, color: Colors.amber, size: 16),
            const SizedBox(width: 4),
            Text(
              _currentMovie.rating.toStringAsFixed(1),
              style: const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        if (_currentMovie.releaseYear.isNotEmpty)
          Text(_currentMovie.releaseYear, style: const TextStyle(color: AppColors.textSecondary)),
        if (_currentMovie.runtimeMinutes != null && _currentMovie.runtimeMinutes! > 0)
          Text(
            '${_currentMovie.runtimeMinutes} min',
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: _currentMovie.isUpcoming
                ? Colors.amber.withValues(alpha: 0.2)
                : (!_currentMovie.isDigitalReleased
                    ? Colors.orange.withValues(alpha: 0.2)
                    : AppColors.primary.withValues(alpha: 0.2)),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: _currentMovie.isUpcoming
                  ? Colors.amber
                  : (!_currentMovie.isDigitalReleased ? Colors.orange : AppColors.primary),
            ),
          ),
          child: Text(
            _currentMovie.isUpcoming
                ? 'UPCOMING'
                : (!_currentMovie.isDigitalReleased ? 'IN THEATERS' : 'FREE HD'),
            style: TextStyle(
              color: _currentMovie.isUpcoming
                  ? Colors.amber
                  : (!_currentMovie.isDigitalReleased ? Colors.orange : AppColors.primary),
              fontSize: 10,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }
}
