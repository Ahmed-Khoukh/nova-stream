import 'dart:async';
import 'package:dio/dio.dart';
import '../../domain/models/stream_provider.dart';
import '../../domain/models/stream_source.dart';
import 'stream_health_checker.dart';

/// Parallel Stream Racing Engine ("Hedged Requests").
/// Fires concurrent provider requests, performs fast health validation,
/// prioritizes quality within a 500ms window, and cancels losing in-flight requests.
class StreamRacerService {
  final List<StreamProvider> providers;
  final StreamHealthChecker healthChecker;

  StreamRacerService({
    required this.providers,
    StreamHealthChecker? customHealthChecker,
  }) : healthChecker = customHealthChecker ?? StreamHealthChecker();

  /// Races all registered providers to find the fastest, highest-quality valid stream.
  Future<StreamSource?> race({
    required int tmdbId,
    required String title,
    required bool isTv,
    int? season,
    int? episode,
    int? year,
    int? expectedRuntimeMinutes,
    bool isShortFilm = false,
    String? originalLanguage,
    Duration qualityWindow = const Duration(milliseconds: 500),
    Duration timeout = const Duration(seconds: 10),
    Set<String> excludeProviderIds = const {},
    CancelToken? cancelToken,
  }) async {
    final activeProviders = excludeProviderIds.isEmpty
        ? providers
        : providers.where((p) => !excludeProviderIds.contains(p.id)).toList();
    if (activeProviders.isEmpty) return null;
    if (cancelToken != null && cancelToken.isCancelled) return null;

    final masterCancelToken = CancelToken();
    final discovered = <StreamSource>[];
    final completer = Completer<StreamSource?>();
    Timer? qualityTimer;

    if (cancelToken != null) {
      cancelToken.whenCancel.then((_) {
        qualityTimer?.cancel();
        if (!masterCancelToken.isCancelled) {
          masterCancelToken.cancel('caller_cancelled');
        }
        if (!completer.isCompleted) {
          completer.complete(null);
        }
      });
    }

    void pickWinner() {
      if (completer.isCompleted) return;
      qualityTimer?.cancel();
      masterCancelToken.cancel();

      if (discovered.isEmpty) {
        completer.complete(null);
        return;
      }

      // Sort discovered: highest qualityRank first, then lowest latency
      discovered.sort((a, b) {
        final rankCmp = b.qualityRank.compareTo(a.qualityRank);
        if (rankCmp != 0) return rankCmp;
        final latA = a.latencyMs ?? 99999;
        final latB = b.latencyMs ?? 99999;
        return latA.compareTo(latB);
      });

      final winner = discovered.first;
      final otherCandidates = discovered.sublist(1);

      // Merge winner's pre-existing internal backup sources with other race candidates
      final combinedBackups = <StreamSource>[
        ...winner.backupSources,
        ...otherCandidates,
      ];
      final seenUrls = {winner.url};
      final uniqueBackups = <StreamSource>[];
      for (final b in combinedBackups) {
        if (!seenUrls.contains(b.url)) {
          seenUrls.add(b.url);
          uniqueBackups.add(b);
        }
      }

      completer.complete(winner.copyWith(backupSources: uniqueBackups));
    }

    // Sort providers by priority before launching
    final sortedProviders = List<StreamProvider>.from(activeProviders)
      ..sort((a, b) => a.priority.compareTo(b.priority));

    var activeTasks = sortedProviders.length;

    for (final provider in sortedProviders) {
      provider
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
            cancelToken: masterCancelToken,
          )
          .then((source) async {
            if (completer.isCompleted || source == null) return;

            final health = await healthChecker.check(
              source,
              cancelToken: masterCancelToken,
            );

            if (health.isValid && !completer.isCompleted) {
              final activeSource = health.promotedSource ?? source;
              final verified = activeSource.copyWith(latencyMs: health.latencyMs);
              discovered.add(verified);

              // If top priority provider returned 1080p or 4K, finish immediately!
              if (provider.priority == 0 && verified.qualityRank >= 1080) {
                pickWinner();
                return;
              }

              // If we found a stream, start quality window timer if not already active
              qualityTimer ??= Timer(qualityWindow, pickWinner);
            }
          })
          .catchError((_) {
            // Provider failed or was cancelled; ignore
          })
          .whenComplete(() {
            activeTasks--;
            // If all tasks finished and we have results, pick immediately
            if (activeTasks <= 0 && !completer.isCompleted) {
              pickWinner();
            }
          });
    }

    // Safety timeout to avoid hanging indefinitely
    final timeoutTimer = Timer(timeout, () {
      if (!completer.isCompleted) {
        pickWinner();
      }
    });

    final result = await completer.future;
    timeoutTimer.cancel();
    qualityTimer?.cancel();
    return result;
  }

  /// Queries all non-excluded providers concurrently, health-checks results, and
  /// returns a deduplicated list sorted by quality descending, then latency.
  Future<List<StreamSource>> collectAll({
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
    Duration timeout = const Duration(seconds: 7),
    CancelToken? cancelToken,
  }) async {
    final activeProviders = excludeProviderIds.isEmpty
        ? providers
        : providers.where((p) => !excludeProviderIds.contains(p.id)).toList();
    if (activeProviders.isEmpty || (cancelToken != null && cancelToken.isCancelled)) {
      return [];
    }

    final candidates = <StreamSource>[];
    await Future.wait(
      activeProviders.map((provider) async {
        try {
          final source = await provider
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
                cancelToken: cancelToken,
              )
              .timeout(timeout, onTimeout: () => null)
              .catchError((_) => null);
          if (source == null || (cancelToken != null && cancelToken.isCancelled)) {
            return;
          }

          final health = await healthChecker.check(
            source,
            timeout: const Duration(seconds: 3),
            cancelToken: cancelToken,
          );
          if (health.isValid) {
            final active = (health.promotedSource ?? source).copyWith(latencyMs: health.latencyMs);
            candidates.add(active);
            candidates.addAll(active.backupSources);
          }
        } catch (_) {}
      }),
    );

    final seenUrls = <String>{};
    final unique = <StreamSource>[];
    for (final s in candidates) {
      if (seenUrls.add(s.url)) {
        unique.add(s);
      }
    }

    unique.sort((a, b) {
      final rankCmp = b.qualityRank.compareTo(a.qualityRank);
      if (rankCmp != 0) return rankCmp;
      return (a.latencyMs ?? 99999).compareTo(b.latencyMs ?? 99999);
    });
    return unique;
  }
}
