import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/tv_focusable.dart';
import '../../../vod/data/sources/open_subtitles_service.dart';
import '../../../vod/domain/models/stream_source.dart';
import '../../logic/player_stream_helpers.dart';

Widget _buildSubtitleAdjustChip(String label, VoidCallback onPressed, {bool secondary = false}) {
  return TvFocusable(
    onPressed: onPressed,
    child: Container(
      padding: EdgeInsets.symmetric(horizontal: secondary ? 8 : 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white12,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: secondary ? AppColors.textSecondary : AppColors.textPrimary,
          fontSize: 12,
          fontWeight: secondary ? FontWeight.normal : FontWeight.bold,
        ),
      ),
    ),
  );
}

Widget _buildSubtitleControlBar({
  required IconData icon,
  required String label,
  required List<Widget> actions,
}) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: AppColors.surfaceHighlight,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: Colors.white10),
    ),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      runAlignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: AppColors.primary, size: 18),
            const SizedBox(width: 8),
            Text(
              label,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ],
        ),
        Row(mainAxisSize: MainAxisSize.min, children: actions),
      ],
    ),
  );
}

Widget _buildSheetHandle() {
  return Center(
    child: Container(
      width: 40,
      height: 4,
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white24,
        borderRadius: BorderRadius.circular(2),
      ),
    ),
  );
}

Future<void> showPlayerAudioSheet({
  required BuildContext context,
  required List<AudioTrack> audioTracks,
  required String selectedTrackId,
  required List<StreamSource> availableSources,
  required String activeStreamUrl,
  required void Function(StreamSource source) onSwitchSource,
  required void Function(AudioTrack track) onSelectAudioTrack,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (modalCtx) {
      final maxHeight = MediaQuery.sizeOf(modalCtx).height * 0.75;
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildSheetHandle(),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Select Audio Track',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: AppColors.textSecondary, size: 20),
                      onPressed: () => Navigator.of(modalCtx).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (availableSources.any((s) => s.audioType == StreamAudioType.dubbed)) ...[
                  const Padding(
                    padding: EdgeInsets.only(bottom: 6),
                    child: Text(
                      'Audio Version (Original vs. Dubbed)',
                      style: TextStyle(
                        color: AppColors.primary,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  for (final variant in [
                    ...availableSources.where((s) => s.audioType == StreamAudioType.original).take(1),
                    ...availableSources.where((s) => s.audioType == StreamAudioType.dubbed).take(1),
                  ])
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3.0),
                      child: TvFocusable(
                        autofocus: variant.url == activeStreamUrl,
                        onPressed: () {
                          onSwitchSource(variant);
                          Navigator.of(modalCtx).pop();
                        },
                        child: ListTile(
                          leading: Icon(
                            variant.url == activeStreamUrl
                                ? Icons.check_circle
                                : Icons.radio_button_unchecked,
                            color: variant.url == activeStreamUrl
                                ? AppColors.primary
                                : AppColors.textSecondary,
                          ),
                          title: Text(
                            variant.audioType == StreamAudioType.dubbed
                                ? 'Arabic Dubbed (مدبلج)'
                                : 'Original Voice + Arabic Subs (مترجم)',
                            style: TextStyle(
                              color: variant.url == activeStreamUrl
                                  ? AppColors.primary
                                  : AppColors.textPrimary,
                              fontWeight: variant.url == activeStreamUrl
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                          subtitle: Text(
                            variant.serverName,
                            style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                  const Divider(color: Colors.white12, height: 20),
                ],
                if (audioTracks.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24.0),
                    child: Center(
                      child: Text(
                        'No alternate audio tracks found.',
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: audioTracks.length,
                      itemBuilder: (context, index) {
                        final track = audioTracks[index];
                        final isSelected = selectedTrackId == track.id;
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4.0),
                          child: TvFocusable(
                            autofocus: isSelected,
                            onPressed: () {
                              onSelectAudioTrack(track);
                              Navigator.of(modalCtx).pop();
                            },
                            child: ListTile(
                              leading: Icon(
                                isSelected ? Icons.check_circle : Icons.radio_button_unchecked,
                                color: isSelected ? AppColors.primary : AppColors.textSecondary,
                              ),
                              title: Text(
                                track.title?.isNotEmpty == true ? track.title! : 'Audio Track ${track.id}',
                                style: TextStyle(
                                  color: isSelected ? AppColors.primary : AppColors.textPrimary,
                                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                ),
                              ),
                              subtitle: track.language != null
                                  ? Text(track.language!, style: const TextStyle(color: AppColors.textSecondary))
                                  : null,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

Future<void> showPlayerSubtitleSheet({
  required BuildContext context,
  required List<SubtitleTrack> subTracks,
  required List<SubtitleItem> onlineSubs,
  required String currentSubId,
  required String? activeSubtitleUrl,
  required String? activeOnlineSubtitleId,
  required double initialSubtitleDelaySeconds,
  required double initialSubtitleFontSize,
  required Future<double> Function(double delta) onAdjustSubtitleDelay,
  required Future<double> Function() onResetSubtitleDelay,
  required double Function(double targetSize, String bannerLabel) onSetSubtitleFontSize,
  required VoidCallback onDisableSubtitles,
  required void Function(SubtitleItem onlineSub, String resolvedUrl) onSelectOnlineSubtitle,
  required void Function(SubtitleTrack track) onSelectEmbeddedSubtitle,
  required void Function(String message) onShowBanner,
}) {
  double subtitleDelaySeconds = initialSubtitleDelaySeconds;
  double subtitleFontSize = initialSubtitleFontSize;

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (modalCtx) {
      final maxHeight = MediaQuery.sizeOf(modalCtx).height * 0.85;
      return StatefulBuilder(
        builder: (modalCtx, setModalState) {
          final isNoneSelected = currentSubId == 'no' ||
              currentSubId == 'none' ||
              (activeSubtitleUrl == null && currentSubId == 'auto');
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildSheetHandle(),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'Subtitles & Synchronization (RTL Arabic)',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, color: AppColors.textSecondary, size: 20),
                          onPressed: () => Navigator.of(modalCtx).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    // D-Pad Subtitle Delay & Font Size Controls
                    _buildSubtitleControlBar(
                      icon: Icons.sync,
                      label:
                          'Timing: ${subtitleDelaySeconds >= 0 ? "+" : ""}${subtitleDelaySeconds.toStringAsFixed(1)}s',
                      actions: [
                        _buildSubtitleAdjustChip('-0.5s', () async {
                          final updated = await onAdjustSubtitleDelay(-0.5);
                          if (modalCtx.mounted) setModalState(() => subtitleDelaySeconds = updated);
                        }),
                        const SizedBox(width: 6),
                        _buildSubtitleAdjustChip('Reset', () async {
                          final updated = await onResetSubtitleDelay();
                          if (modalCtx.mounted) setModalState(() => subtitleDelaySeconds = updated);
                        }, secondary: true),
                        const SizedBox(width: 6),
                        _buildSubtitleAdjustChip('+0.5s', () async {
                          final updated = await onAdjustSubtitleDelay(0.5);
                          if (modalCtx.mounted) setModalState(() => subtitleDelaySeconds = updated);
                        }),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _buildSubtitleControlBar(
                      icon: Icons.format_size,
                      label: 'Size: ${subtitleFontSize.round()}',
                      actions: [
                        _buildSubtitleAdjustChip('A-', () {
                          final updated = onSetSubtitleFontSize(subtitleFontSize - 4, 'Subtitle Size: {size}');
                          setModalState(() => subtitleFontSize = updated);
                        }),
                        const SizedBox(width: 6),
                        _buildSubtitleAdjustChip('Reset', () {
                          final updated = onSetSubtitleFontSize(
                            defaultSubtitleFontSize,
                            'Subtitle Size: {size} (Reset)',
                          );
                          setModalState(() => subtitleFontSize = updated);
                        }, secondary: true),
                        const SizedBox(width: 6),
                        _buildSubtitleAdjustChip('A+', () {
                          final updated = onSetSubtitleFontSize(subtitleFontSize + 4, 'Subtitle Size: {size}');
                          setModalState(() => subtitleFontSize = updated);
                        }),
                      ],
                    ),
                    const SizedBox(height: 12),

                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          TvFocusable(
                            autofocus: isNoneSelected,
                            onPressed: () {
                              onDisableSubtitles();
                              Navigator.of(modalCtx).pop();
                            },
                            child: ListTile(
                              leading: Icon(
                                isNoneSelected ? Icons.check_circle : Icons.radio_button_unchecked,
                                color: isNoneSelected ? AppColors.primary : AppColors.textSecondary,
                              ),
                              title: const Text('Disable Subtitles', style: TextStyle(color: AppColors.textPrimary)),
                            ),
                          ),
                          if (onlineSubs.isNotEmpty) ...[
                            const Padding(
                              padding: EdgeInsets.only(top: 12, bottom: 6, left: 12, right: 12),
                              child: Text(
                                'Online Arabic Subtitles (SubDL / OpenSubtitles)',
                                style: TextStyle(
                                  color: AppColors.primary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            for (final onlineSub in onlineSubs) ...[
                              Builder(
                                builder: (_) {
                                  final isOnlineSelected = activeOnlineSubtitleId == onlineSub.id;
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 2.0),
                                    child: TvFocusable(
                                      autofocus: isOnlineSelected,
                                      onPressed: () async {
                                        String resolvedUrl = onlineSub.url;
                                        if (ServiceLocator.instance.isInitialized) {
                                          final localPath = await ServiceLocator.instance.unifiedSubtitleService
                                              .downloadSubtitleToLocal(onlineSub);
                                          if (!modalCtx.mounted) return;
                                          if (localPath == null || localPath.isEmpty) {
                                            onShowBanner('Subtitle unavailable (invalid file)');
                                            Navigator.of(modalCtx).pop();
                                            return;
                                          }
                                          resolvedUrl = localPath;
                                        }
                                        if (!modalCtx.mounted) return;
                                        onSelectOnlineSubtitle(onlineSub, resolvedUrl);
                                        Navigator.of(modalCtx).pop();
                                      },
                                      child: ListTile(
                                        leading: Icon(
                                          isOnlineSelected ? Icons.check_circle : Icons.radio_button_unchecked,
                                          color: isOnlineSelected ? AppColors.primary : AppColors.textSecondary,
                                        ),
                                        title: Text(
                                          onlineSub.displayTitle,
                                          style: TextStyle(
                                            color: isOnlineSelected ? AppColors.primary : AppColors.textPrimary,
                                            fontWeight: isOnlineSelected ? FontWeight.bold : FontWeight.w600,
                                            fontSize: 14,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        subtitle: Text(
                                          onlineSub.fileName ?? 'Arabic Translation',
                                          style: const TextStyle(
                                            color: AppColors.textSecondary,
                                            fontSize: 12,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ],
                          if (subTracks.isNotEmpty) ...[
                            const Padding(
                              padding: EdgeInsets.only(top: 12, bottom: 6, left: 12, right: 12),
                              child: Text(
                                'Embedded Video Tracks',
                                style: TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            for (final track in subTracks)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 2.0),
                                child: TvFocusable(
                                  onPressed: () {
                                    onSelectEmbeddedSubtitle(track);
                                    Navigator.of(modalCtx).pop();
                                  },
                                  child: ListTile(
                                    leading: Icon(
                                      currentSubId == track.id ? Icons.check_circle : Icons.radio_button_unchecked,
                                      color: currentSubId == track.id ? AppColors.primary : AppColors.textSecondary,
                                    ),
                                    title: Text(
                                      track.title?.isNotEmpty == true ? track.title! : 'Subtitle Track ${track.id}',
                                      style: TextStyle(
                                        color: currentSubId == track.id ? AppColors.primary : AppColors.textPrimary,
                                        fontWeight: currentSubId == track.id ? FontWeight.bold : FontWeight.normal,
                                        fontSize: 14,
                                      ),
                                    ),
                                    subtitle: track.language != null
                                        ? Text(
                                            track.language!,
                                            style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                                          )
                                        : null,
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
            ),
          );
        },
      );
    },
  );
}

Future<void> showPlayerServerSheet({
  required BuildContext context,
  required List<StreamSource> Function() getAvailableSources,
  required String activeStreamUrl,
  required bool canSearchAdditionalServers,
  required void Function(StreamSource source) onSwitchSource,
  required Future<int> Function() onFetchAdditionalServers,
  required VoidCallback onRescueToWebPlayer,
}) {
  bool isSearching = false;
  String? searchStatus;

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (modalCtx) {
      final maxHeight = MediaQuery.sizeOf(modalCtx).height * 0.75;
      return StatefulBuilder(
        builder: (modalCtx, setModalState) {
          final sources = getAvailableSources();
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildSheetHandle(),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Select Streaming Server (${sources.length})',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, color: AppColors.textSecondary, size: 20),
                          onPressed: () => Navigator.of(modalCtx).pop(),
                        ),
                      ],
                    ),
                    const Divider(color: Colors.white12),
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: sources.length,
                        itemBuilder: (context, index) {
                          final source = sources[index];
                          final isSelected = sanitizeStreamUrl(source.url) == activeStreamUrl;
                          final audioTag = source.audioType == StreamAudioType.dubbed ? 'Dubbed • ' : '';
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4.0),
                            child: TvFocusable(
                              autofocus: isSelected,
                              onPressed: () {
                                onSwitchSource(source);
                                Navigator.of(modalCtx).pop();
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? AppColors.primary.withValues(alpha: 0.2)
                                      : AppColors.surfaceHighlight,
                                  borderRadius: BorderRadius.circular(8),
                                  border: isSelected ? Border.all(color: AppColors.primary) : null,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.dns_rounded,
                                      color: isSelected ? AppColors.primary : AppColors.textSecondary,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            source.serverName,
                                            style: TextStyle(
                                              color: isSelected ? AppColors.primary : AppColors.textPrimary,
                                              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                            ),
                                          ),
                                          Text(
                                            '$audioTag${source.quality} • ${source.latencyMs != null ? '${source.latencyMs}ms' : 'FastCDN'}',
                                            style: const TextStyle(
                                              color: AppColors.textSecondary,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (isSelected)
                                      const Icon(Icons.check, color: AppColors.primary, size: 20),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    if (canSearchAdditionalServers) ...[
                      const SizedBox(height: 8),
                      if (searchStatus != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            searchStatus!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                          ),
                        ),
                      TvFocusable(
                        onPressed: isSearching
                            ? null
                            : () async {
                                setModalState(() {
                                  isSearching = true;
                                  searchStatus = 'Searching pure-HTTP servers...';
                                });
                                final addedCount = await onFetchAdditionalServers();
                                if (!modalCtx.mounted) return;
                                setModalState(() {
                                  isSearching = false;
                                  searchStatus = addedCount > 0
                                      ? 'Added $addedCount server${addedCount == 1 ? '' : 's'}'
                                      : 'No additional healthy servers found';
                                });
                              },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppColors.primary.withValues(alpha: 0.5)),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (isSearching)
                                const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
                                )
                              else
                                const Icon(Icons.refresh_rounded, color: AppColors.primary, size: 18),
                              const SizedBox(width: 8),
                              Text(
                                isSearching ? 'Searching Servers...' : 'Find Other Servers',
                                style: const TextStyle(
                                  color: AppColors.primary,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TvFocusable(
                        onPressed: () {
                          Navigator.of(modalCtx).pop();
                          onRescueToWebPlayer();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          decoration: BoxDecoration(
                            color: Colors.white10,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.white24),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.open_in_browser, color: AppColors.textPrimary, size: 18),
                              SizedBox(width: 8),
                              Text(
                                'Watch in Web Player (Rescue)',
                                style: TextStyle(
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}
