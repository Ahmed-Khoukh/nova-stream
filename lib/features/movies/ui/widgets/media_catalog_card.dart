import 'package:flutter/material.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/tv_focusable.dart';
import '../../../vod/data/models/tmdb_media_item.dart';

/// Reusable TV-focused catalog card supporting TMDB media items and IPTV streams.
class MediaCatalogCard extends StatelessWidget {
  final String title;
  final String? posterUrl;
  final String? subtitle;
  final double? rating;
  final String? releaseYear;
  final bool isUpcoming;
  final bool isMovie;
  final bool autofocus;
  final VoidCallback onPressed;

  const MediaCatalogCard({
    super.key,
    required this.title,
    this.posterUrl,
    this.subtitle,
    this.rating,
    this.releaseYear,
    this.isUpcoming = false,
    this.isMovie = true,
    this.autofocus = false,
    required this.onPressed,
  });

  factory MediaCatalogCard.tmdb({
    Key? key,
    required TmdbMediaItem item,
    bool autofocus = false,
    required VoidCallback onPressed,
  }) {
    return MediaCatalogCard(
      key: key,
      title: item.title,
      posterUrl: item.posterUrl,
      subtitle: item.releaseYear,
      rating: item.rating,
      releaseYear: item.releaseYear,
      isUpcoming: item.isUpcoming,
      isMovie: item.isMovie,
      autofocus: autofocus,
      onPressed: onPressed,
    );
  }

  factory MediaCatalogCard.iptv({
    Key? key,
    required StreamEntry stream,
    bool autofocus = false,
    required VoidCallback onPressed,
  }) {
    return MediaCatalogCard(
      key: key,
      title: stream.title,
      posterUrl: (stream.logoUrl != null && stream.logoUrl!.isNotEmpty) ? stream.logoUrl : null,
      subtitle: stream.categoryName,
      rating: stream.rating,
      isMovie: stream.streamType != 'series',
      autofocus: autofocus,
      onPressed: onPressed,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isTv = MediaQuery.sizeOf(context).width >= 840;
    final titleSize = isTv ? 15.0 : 13.0;
    final metaSize = isTv ? 13.0 : 11.0;

    return TvFocusable(
      autofocus: autofocus,
      onPressed: onPressed,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Container(
                    color: AppColors.surfaceHighlight,
                    child: posterUrl != null
                        ? Image.network(
                            posterUrl!,
                            cacheWidth: 300,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Center(
                              child: Icon(
                                isMovie ? Icons.movie : Icons.tv,
                                size: 40,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          )
                        : Center(
                            child: Icon(
                              isMovie ? Icons.movie : Icons.tv,
                              size: 40,
                              color: AppColors.textSecondary,
                            ),
                          ),
                  ),
                  if (isUpcoming)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.amber.shade900.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: Colors.amber, width: 0.8),
                        ),
                        child: Text(
                          (releaseYear != null && releaseYear!.isNotEmpty) ? releaseYear! : 'SOON',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.bold,
                    fontSize: titleSize,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                if (rating != null && rating! > 0)
                  Row(
                    children: [
                      const Icon(Icons.star, color: Colors.amber, size: 12),
                      const SizedBox(width: 2),
                      Text(
                        rating!.toStringAsFixed(1),
                        style: TextStyle(color: AppColors.textSecondary, fontSize: metaSize),
                      ),
                      if (releaseYear != null && releaseYear!.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Text(
                          releaseYear!,
                          style: TextStyle(color: AppColors.textTertiary, fontSize: metaSize),
                        ),
                      ],
                    ],
                  )
                else if (subtitle != null)
                  Text(
                    subtitle!,
                    style: TextStyle(color: AppColors.textTertiary, fontSize: metaSize),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
