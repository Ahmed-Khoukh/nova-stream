import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/theme/app_colors.dart';
import '../data/sources/headless_stream_sniffer.dart';
import '../data/sources/open_subtitles_service.dart';
import '../data/sources/stream_racer_service.dart';
import '../data/sources/torrserver_stream_provider.dart';
import '../domain/models/stream_source.dart';

/// Request parameters for launching stream playback.
class PlayMediaRequest {
  final int tmdbId;
  final String title;
  final String? originalTitle;
  final bool isTv;
  final int? season;
  final int? episode;
  final String? episodeTitle;
  final int? year;
  final int? expectedDurationMinutes;
  final bool isShortFilm;
  final bool isTurkish;
  final String? originalLanguage;
  final String? posterUrl;
  final int? initialPositionSeconds;

  const PlayMediaRequest({
    required this.tmdbId,
    required this.title,
    this.originalTitle,
    required this.isTv,
    this.season,
    this.episode,
    this.episodeTitle,
    this.year,
    this.expectedDurationMinutes,
    this.isShortFilm = false,
    this.isTurkish = false,
    this.originalLanguage,
    this.posterUrl,
    this.initialPositionSeconds,
  });
}

/// Centralized, resilient stream playback launcher for NovaStream IPTV.
/// Encapsulates cancellable progress dialogs, intelligent community and Western
/// stream racing, native libmpv player launching, and automatic web player fallback.
class StreamPlaybackLauncher {
  static Future<StreamSource?> _raceTier1({
    required int tmdbId,
    required String title,
    required bool isTv,
    int? season,
    int? episode,
    int? year,
    int? expectedRuntimeMinutes,
    bool isShortFilm = false,
    String? originalLanguage,
    Set<String> excludeProviderIds = const {},
    required Duration raceTimeout,
    required CancelToken cancelToken,
    StreamRacerService? racerService,
  }) async {
    return (racerService ?? ServiceLocator.instance.streamRacerService)
        .race(
          tmdbId: tmdbId,
          title: title,
          isTv: isTv,
          season: season,
          episode: episode,
          year: year,
          expectedRuntimeMinutes: expectedRuntimeMinutes,
          isShortFilm: isShortFilm,
          originalLanguage: originalLanguage,
          excludeProviderIds: excludeProviderIds,
          timeout: raceTimeout,
          cancelToken: cancelToken,
        )
        .timeout(
          raceTimeout + const Duration(seconds: 1),
          onTimeout: () => null,
        );
  }

  static Future<StreamSource?> _runSniffer({
    required int tmdbId,
    required bool isTv,
    int? season,
    int? episode,
    Duration perProviderTimeout = const Duration(seconds: 4),
    required CancelToken cancelToken,
    HeadlessStreamSniffer? sniffer,
  }) async {
    if (cancelToken.isCancelled || (sniffer == null && !ServiceLocator.instance.isInitialized)) return null;
    final sniffCancelToken = CancelToken();
    cancelToken.whenCancel.then((_) {
      if (!sniffCancelToken.isCancelled) sniffCancelToken.cancel('caller_cancelled');
    });
    return (sniffer ?? ServiceLocator.instance.headlessStreamSniffer)
        .sniff(
          tmdbId: tmdbId,
          isTv: isTv,
          season: season,
          episode: episode,
          perProviderTimeout: perProviderTimeout,
          cancelToken: sniffCancelToken,
        )
        .timeout(
          perProviderTimeout * 2 + const Duration(seconds: 3),
          onTimeout: () {
            if (!sniffCancelToken.isCancelled) sniffCancelToken.cancel('sniff_timeout');
            return null;
          },
        );
  }

  static void _cleanupTorrSource(
    StreamSource? source, {
    TorrServerStreamProvider? torrProvider,
  }) {
    if (source == null) return;
    final provider = torrProvider ??
        (ServiceLocator.instance.isInitialized ? ServiceLocator.instance.torrServerProvider : null);
    if (provider == null) return;
    final hash = Uri.tryParse(source.url)?.queryParameters['link'];
    if (hash != null && hash.isNotEmpty) {
      unawaited(provider.removeTorrent(hash));
    }
  }

  static Future<({List<SubtitleItem> subs, String? subUrl})> _prepareSubtitles({
    required Future<List<SubtitleItem>> subtitleFuture,
    required String? initialSubUrl,
    required CancelToken cancelToken,
  }) async {
    List<SubtitleItem> resolvedSubs = [];
    String? finalSubUrl = initialSubUrl;
    try {
      resolvedSubs = await subtitleFuture.timeout(const Duration(milliseconds: 1500), onTimeout: () => []);
      if ((finalSubUrl == null || finalSubUrl.isEmpty) && resolvedSubs.isNotEmpty) {
        finalSubUrl = await ServiceLocator.instance.unifiedSubtitleService
            .downloadSubtitleToLocal(resolvedSubs.first, cancelToken: cancelToken)
            .timeout(const Duration(milliseconds: 1500), onTimeout: () => null);
      }
    } catch (_) {}
    return (subs: resolvedSubs, subUrl: finalSubUrl);
  }

  @visibleForTesting
  static Future<StreamSource?> raceGlobalNativeStreamForTest({
    required int tmdbId,
    required String title,
    required bool isTv,
    int? season,
    int? episode,
    int? year,
    int? expectedRuntimeMinutes,
    bool isShortFilm = false,
    String? originalLanguage,
    Set<String> excludeProviderIds = const {},
    required Duration raceTimeout,
    Duration sniffPerProviderTimeout = const Duration(seconds: 4),
    required CancelToken cancelToken,
    StreamRacerService? racerService,
    TorrServerStreamProvider? torrProvider,
    HeadlessStreamSniffer? sniffer,
  }) =>
      _raceGlobalNativeStream(
        tmdbId: tmdbId,
        title: title,
        isTv: isTv,
        season: season,
        episode: episode,
        year: year,
        expectedRuntimeMinutes: expectedRuntimeMinutes,
        isShortFilm: isShortFilm,
        originalLanguage: originalLanguage,
        excludeProviderIds: excludeProviderIds,
        raceTimeout: raceTimeout,
        sniffPerProviderTimeout: sniffPerProviderTimeout,
        cancelToken: cancelToken,
        racerService: racerService,
        torrProvider: torrProvider,
        sniffer: sniffer,
      );

  static Future<StreamSource?> _raceGlobalNativeStream({
    required int tmdbId,
    required String title,
    required bool isTv,
    int? season,
    int? episode,
    int? year,
    int? expectedRuntimeMinutes,
    bool isShortFilm = false,
    String? originalLanguage,
    Set<String> excludeProviderIds = const {},
    required Duration raceTimeout,
    Duration sniffPerProviderTimeout = const Duration(seconds: 4),
    required CancelToken cancelToken,
    StreamRacerService? racerService,
    TorrServerStreamProvider? torrProvider,
    HeadlessStreamSniffer? sniffer,
  }) async {
    // Launch local TorrServer P2P in parallel with Tier 1 (300ms instant skip when not running;
    // cancels and drops from TorrServer RAM immediately if Tier 1 wins).
    CancelToken? torrCancelToken;
    Future<StreamSource?>? torrFuture;
    final activeTorrProvider = torrProvider ??
        (ServiceLocator.instance.isInitialized ? ServiceLocator.instance.torrServerProvider : null);
    if (activeTorrProvider != null) {
      final localTorrToken = CancelToken();
      torrCancelToken = localTorrToken;
      cancelToken.whenCancel.then((_) {
        if (!localTorrToken.isCancelled) localTorrToken.cancel('caller_cancelled');
      });
      torrFuture = activeTorrProvider
          .resolve(
            tmdbId: tmdbId,
            title: title,
            isTv: isTv,
            season: season,
            episode: episode,
            year: year,
            expectedRuntimeMinutes: expectedRuntimeMinutes,
            isShortFilm: isShortFilm,
            originalLanguage: originalLanguage,
            cancelToken: localTorrToken,
          )
          .timeout(
            const Duration(seconds: 15),
            onTimeout: () {
              if (!localTorrToken.isCancelled) {
                localTorrToken.cancel('torrserver_timeout');
              }
              return null;
            },
          );
    }

    final winner = await _raceTier1(
      tmdbId: tmdbId,
      title: title,
      isTv: isTv,
      season: season,
      episode: episode,
      year: year,
      expectedRuntimeMinutes: expectedRuntimeMinutes,
      isShortFilm: isShortFilm,
      originalLanguage: originalLanguage,
      excludeProviderIds: excludeProviderIds,
      raceTimeout: raceTimeout,
      cancelToken: cancelToken,
      racerService: racerService,
    );

    void cleanupUnusedTorr(Future<StreamSource?>? torrFuture) {
      if (torrFuture == null) return;
      unawaited(
        torrFuture.then(
          (src) => _cleanupTorrSource(src, torrProvider: activeTorrProvider),
          onError: (_) {},
        ),
      );
    }

    if (winner != null ||
        cancelToken.isCancelled ||
        (sniffer == null && !ServiceLocator.instance.isInitialized)) {
      if (torrCancelToken != null && !torrCancelToken.isCancelled) {
        torrCancelToken.cancel(winner != null ? 'tier1_won' : 'caller_cancelled');
      }
      cleanupUnusedTorr(torrFuture);
      return winner;
    }

    final torrSource = torrFuture != null ? await torrFuture : null;
    if (cancelToken.isCancelled) {
      cleanupUnusedTorr(torrFuture);
      return null;
    }
    if (torrSource != null) {
      return torrSource;
    }

    debugPrint('[StreamPlaybackLauncher] Tier 1 & TorrServer missed for "$title"; attempting headless sniffer for native playback...');
    return _runSniffer(
      tmdbId: tmdbId,
      isTv: isTv,
      season: season,
      episode: episode,
      perProviderTimeout: sniffPerProviderTimeout,
      cancelToken: cancelToken,
      sniffer: sniffer,
    );
  }

  static Future<void> launchRequest({
    required BuildContext context,
    required PlayMediaRequest request,
  }) =>
      launch(
        context: context,
        tmdbId: request.tmdbId,
        title: request.title,
        originalTitle: request.originalTitle,
        isTv: request.isTv,
        season: request.season,
        episode: request.episode,
        episodeTitle: request.episodeTitle,
        year: request.year,
        expectedDurationMinutes: request.expectedDurationMinutes,
        isShortFilm: request.isShortFilm,
        isTurkish: request.isTurkish,
        originalLanguage: request.originalLanguage,
        posterUrl: request.posterUrl,
        initialPositionSeconds: request.initialPositionSeconds,
      );

  static Future<void> launch({
    required BuildContext context,
    required int tmdbId,
    required String title,
    String? originalTitle,
    required bool isTv,
    int? season,
    int? episode,
    String? episodeTitle,
    int? year,
    int? expectedDurationMinutes,
    bool isShortFilm = false,
    bool isTurkish = false,
    String? originalLanguage,
    String? posterUrl,
    int? initialPositionSeconds,
  }) async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) return;
    if (!context.mounted) return;

    final isArabicOrTurkish = isTurkish ||
        (originalLanguage == 'ar' || originalLanguage == 'tr') ||
        RegExp(r'[\u0600-\u06FF]').hasMatch(cleanTitle) ||
        (originalTitle != null && RegExp(r'[\u0600-\u06FF]').hasMatch(originalTitle));

    debugPrint('[StreamPlaybackLauncher] Launching playback for "$cleanTitle" (TMDB: $tmdbId, isTv: $isTv, isArabicOrTurkish: $isArabicOrTurkish, orig: $originalTitle, lang: $originalLanguage)');

    final cancelToken = CancelToken();

    // Concurrently pre-fetch external Arabic subtitles in parallel with stream racing (0ms perceived latency)
    final subtitleFuture = ServiceLocator.instance.isInitialized
        ? ServiceLocator.instance.unifiedSubtitleService
            .getArabicSubtitles(
              tmdbId: tmdbId,
              isTv: isTv,
              season: season,
              episode: episode,
              cancelToken: cancelToken,
            )
            .timeout(const Duration(seconds: 4), onTimeout: () => [])
        : Future.value(<SubtitleItem>[]);

    bool isSearchingDialogActive = true;
    bool isProgrammaticallyDismissed = false;
    BuildContext? searchingDialogContext;
    ModalRoute<dynamic>? searchingDialogRoute;

    void dismissDialog() {
      if (isSearchingDialogActive) {
        isProgrammaticallyDismissed = true;
        isSearchingDialogActive = false;
        final ctx = searchingDialogContext;
        final route = searchingDialogRoute;
        searchingDialogContext = null;
        searchingDialogRoute = null;

        if (ctx != null && ctx.mounted && route != null && route.isActive) {
          try {
            Navigator.of(ctx).removeRoute(route);
          } catch (e) {
            debugPrint('[StreamPlaybackLauncher] Safe dialog dismissal error: $e');
          }
        }
      }
    }

    // Show Non-blocking Progress Dialog
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) {
        searchingDialogContext = dialogCtx;
        searchingDialogRoute = ModalRoute.of(dialogCtx);

        if (!isSearchingDialogActive) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (dialogCtx.mounted && searchingDialogRoute != null && searchingDialogRoute!.isActive) {
              try {
                Navigator.of(dialogCtx).removeRoute(searchingDialogRoute!);
              } catch (_) {}
            }
          });
          return const SizedBox.shrink();
        }
        return AlertDialog(
          backgroundColor: AppColors.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          content: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(color: AppColors.primary),
                const SizedBox(height: 20),
                Text(
                  isArabicOrTurkish
                      ? (isTv && episode != null
                          ? 'جاري تجهيز: $cleanTitle (الحلقة $episode)...'
                          : 'جاري تجهيز: $cleanTitle...')
                      : (isTv && episode != null
                          ? 'Searching Fast Stream: $cleanTitle (S$season E$episode)...'
                          : 'Searching Fast Stream: $cleanTitle...'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  isArabicOrTurkish
                      ? 'البحث في خوادم السينما وسيرفرات البث عالي السرعة (libmpv)...'
                      : 'Racing Cloud Streams (Zero WebViews)...',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
        );
      },
    ).then((_) {
      if (!isProgrammaticallyDismissed && !cancelToken.isCancelled) {
        debugPrint('[StreamPlaybackLauncher] User dismissed searching dialog - cancelling search token.');
        cancelToken.cancel('user_dismissed');
      }
      isSearchingDialogActive = false;
      searchingDialogContext = null;
      searchingDialogRoute = null;
    });

    bool wasCancelled = false;
    try {
      if (isArabicOrTurkish) {
        final isTurkishContent = isTurkish || originalLanguage == 'tr';

        // Launch Tier 1 Global Original race (MovieBox + Stremio, skipping duplicate CommunityScraper)
        // at t=0 in parallel with Arabic title lookup + CommunityStreamResolver.
        final globalCancelToken = CancelToken();
        cancelToken.whenCancel.then((_) {
          if (!globalCancelToken.isCancelled) globalCancelToken.cancel('caller_cancelled');
        });
        final Future<StreamSource?> globalTier1Future = isTurkishContent
            ? _raceTier1(
                tmdbId: tmdbId,
                title: cleanTitle,
                isTv: isTv,
                season: season,
                episode: episode,
                year: year,
                expectedRuntimeMinutes: expectedDurationMinutes,
                isShortFilm: isShortFilm,
                originalLanguage: originalLanguage ?? 'tr',
                excludeProviderIds: const {'turkish_arab_drama'},
                raceTimeout: const Duration(seconds: 6),
                cancelToken: globalCancelToken,
              )
            : Future.value(null);

        // Dynamic TMDB Arabic Translation Resolution
        String? dynamicArabicTitle;
        if (!RegExp(r'[\u0600-\u06FF]').hasMatch(cleanTitle)) {
          dynamicArabicTitle = await ServiceLocator.instance.tmdbService
              .getArabicTitle(tmdbId, isTv: isTv)
              .timeout(const Duration(seconds: 3), onTimeout: () => null);
        }

        debugPrint('[StreamPlaybackLauncher] Resolving via CommunityStreamResolver for "$cleanTitle" (arabic: "$dynamicArabicTitle", orig: "$originalTitle")...');
        final communityCancelToken = CancelToken();
        cancelToken.whenCancel.then((_) {
          if (!communityCancelToken.isCancelled) communityCancelToken.cancel('caller_cancelled');
        });
        final communitySourceFuture = ServiceLocator.instance.communityStreamResolver
            .resolveStream(
              title: cleanTitle,
              originalTitle: originalTitle,
              arabicTitle: dynamicArabicTitle,
              isTv: isTv,
              season: season,
              episode: episode,
              year: year,
              isTurkish: isTurkish,
              originalLanguage: originalLanguage,
              allowDubbedFallback: isTurkishContent,
              cancelToken: communityCancelToken,
            )
            .timeout(
              const Duration(seconds: 10),
              onTimeout: () {
                if (!communityCancelToken.isCancelled) {
                  communityCancelToken.cancel('community_timeout');
                }
                return null;
              },
            );

        final communitySource = await communitySourceFuture;

        StreamSource? chosenSource;
        if (communitySource != null && communitySource.audioType == StreamAudioType.original) {
          if (!globalCancelToken.isCancelled) {
            globalCancelToken.cancel('community_original_won');
          }
          chosenSource = communitySource;
        } else {
          final globalTier1 = await globalTier1Future;
          if (globalTier1 != null) {
            chosenSource = globalTier1.copyWith(
              audioType: StreamAudioType.original,
              backupSources: [
                ...globalTier1.backupSources,
                if (communitySource != null && communitySource.audioType == StreamAudioType.dubbed)
                  communitySource,
              ],
            );
          } else if (isTurkishContent && !cancelToken.isCancelled) {
            debugPrint('[StreamPlaybackLauncher] Tier 1 race missed for "$cleanTitle"; attempting headless sniffer before dubbed fallback...');
            final sniffed = await _runSniffer(
              tmdbId: tmdbId,
              isTv: isTv,
              season: season,
              episode: episode,
              perProviderTimeout: const Duration(seconds: 4),
              cancelToken: cancelToken,
            );
            if (sniffed != null) {
              chosenSource = sniffed.copyWith(
                audioType: StreamAudioType.original,
                backupSources: [
                  ...sniffed.backupSources,
                  if (communitySource != null && communitySource.audioType == StreamAudioType.dubbed)
                    communitySource,
                ],
              );
            } else {
              chosenSource = communitySource;
            }
          } else {
            chosenSource = communitySource;
          }
        }

        if (chosenSource != null) {
          final subPrep = await _prepareSubtitles(
            subtitleFuture: subtitleFuture,
            initialSubUrl: chosenSource.subtitleUrl,
            cancelToken: cancelToken,
          );
          final resolvedSubs = subPrep.subs;
          final finalSubUrl = subPrep.subUrl;

          dismissDialog();
          if (!context.mounted || cancelToken.isCancelled) {
            _cleanupTorrSource(chosenSource);
            return;
          }

          final streamId = isTv ? 'tmdb_${tmdbId}_s${season}_e$episode' : 'tmdb_$tmdbId';
          final displayTitle = dynamicArabicTitle ??
              (isTurkishContent && originalTitle != null && originalTitle.isNotEmpty ? originalTitle : cleanTitle);
          final playerTitle = isTv && episode != null ? '$displayTitle - الحلقة $episode' : displayTitle;
          final category = isTurkishContent
              ? 'Turkish Drama'
              : (isTv ? 'Arabic Series' : 'Arabic Cinema');

          debugPrint('[StreamPlaybackLauncher] Launching Community/Turkish Stream in native player: ${chosenSource.url}');
          context.push(
            '/player',
            extra: {
              'tmdbId': tmdbId,
              'streamId': streamId,
              'streamUrl': chosenSource.url,
              'title': playerTitle,
              'categoryName': category,
              'isLive': false,
              'httpHeaders': chosenSource.headers,
              'season': season,
              'episode': episode,
              'episodeTitle': episodeTitle,
              'backupSources': chosenSource.backupSources,
              'subtitleUrl': finalSubUrl,
              'subtitles': resolvedSubs,
              'originalLanguage': originalLanguage,
              'audioType': chosenSource.audioType,
              'posterUrl': posterUrl,
              'initialPositionSeconds': initialPositionSeconds,
            },
          );
          return;
        } else {
          // Fail-closed for Arabic & Turkish media: Western embeds do not host Arabic drama
          dismissDialog();
          if (context.mounted && !cancelToken.isCancelled) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  isTurkishContent
                      ? 'لم يتم العثور على سيرفر متاح حالياً للحلقة (Stream not available yet)'
                      : 'لم يتم العثور على سيرفر متاح حالياً لهذا المحتوى (Stream not available yet)',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                ),
                backgroundColor: AppColors.surfaceHighlight,
                duration: const Duration(seconds: 4),
              ),
            );
          }
          return;
        }
      } else {
        // Western Media Stream Racing Path
        int? resolvedDuration = expectedDurationMinutes;
        bool resolvedIsShort = isShortFilm;
        String? resolvedLanguage = originalLanguage;
        if ((resolvedDuration == null || resolvedLanguage == null) && !isTv && ServiceLocator.instance.isInitialized) {
          final details = await ServiceLocator.instance.tmdbService.getMediaDetails(tmdbId, isTv: isTv).timeout(
            const Duration(milliseconds: 1200),
            onTimeout: () => (runtime: null, status: null, digitalReleaseDate: null, originalLanguage: null),
          );
          resolvedDuration = details.runtime;
          resolvedLanguage ??= details.originalLanguage;
          if (resolvedDuration != null && resolvedDuration < 40) resolvedIsShort = true;
        }

        debugPrint('[StreamPlaybackLauncher] Starting stream race for Western media "$cleanTitle" (TMDB: $tmdbId, runtime: $resolvedDuration mins, isShort: $resolvedIsShort, lang: $resolvedLanguage)...');
        final winner = await _raceGlobalNativeStream(
          tmdbId: tmdbId,
          title: cleanTitle,
          isTv: isTv,
          season: season,
          episode: episode,
          year: year,
          expectedRuntimeMinutes: resolvedDuration,
          isShortFilm: resolvedIsShort,
          originalLanguage: resolvedLanguage,
          raceTimeout: const Duration(seconds: 8),
          cancelToken: cancelToken,
        );

        if (winner != null) {
          final subPrep = await _prepareSubtitles(
            subtitleFuture: subtitleFuture,
            initialSubUrl: winner.subtitleUrl,
            cancelToken: cancelToken,
          );
          final resolvedSubs = subPrep.subs;
          final finalSubUrl = subPrep.subUrl;

          dismissDialog();
          if (!context.mounted || cancelToken.isCancelled) {
            _cleanupTorrSource(winner);
            return;
          }

          final streamId = isTv ? 'tmdb_${tmdbId}_s${season}_e$episode' : 'tmdb_$tmdbId';
          final category = isTv
              ? (resolvedLanguage == 'ja'
                  ? 'Anime Series'
                  : (resolvedLanguage == 'ko' ? 'K-Drama' : 'TV Series'))
              : (resolvedLanguage == 'ja'
                  ? 'Anime Movies'
                  : (resolvedLanguage == 'ko' ? 'Korean Cinema' : 'Cinema Movies'));

          debugPrint('[StreamPlaybackLauncher] Launching Western/Global Stream in native player: ${winner.url} (sub: $finalSubUrl)');
          context.push(
            '/player',
            extra: {
              'tmdbId': tmdbId,
              'streamId': streamId,
              'streamUrl': winner.url,
              'title': cleanTitle,
              'categoryName': category,
              'isLive': false,
              'httpHeaders': winner.headers,
              'season': season,
              'episode': episode,
              'episodeTitle': episodeTitle,
              'backupSources': winner.backupSources,
              'subtitleUrl': finalSubUrl,
              'subtitles': resolvedSubs,
              'originalLanguage': resolvedLanguage,
              'expectedDurationMinutes': resolvedDuration,
              'isShortFilm': resolvedIsShort,
              'audioType': winner.audioType,
              'posterUrl': posterUrl,
              'initialPositionSeconds': initialPositionSeconds,
            },
          );
          return;
        }
      }
      wasCancelled = cancelToken.isCancelled;
    } catch (e, st) {
      wasCancelled = cancelToken.isCancelled;
      debugPrint('[StreamPlaybackLauncher] Error resolving media stream: $e\n$st');
    } finally {
      dismissDialog();
      if (!cancelToken.isCancelled) {
        cancelToken.cancel('launch_finished');
      }
    }

    // Web Player Fallback
    if (context.mounted && !wasCancelled) {
      debugPrint('[StreamPlaybackLauncher] Fallback to CinemaPlayerScreen (WebView) for "$cleanTitle"');
      context.push(
        '/cinema-player',
        extra: {
          'tmdbId': tmdbId,
          'title': cleanTitle,
          'isTv': isTv,
          'season': season,
          'episode': episode,
          'episodeTitle': episodeTitle,
        },
      );
    }
  }
}
