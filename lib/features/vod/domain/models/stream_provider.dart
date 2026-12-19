import 'package:dio/dio.dart';
import 'stream_source.dart';

/// Contract for any stream provider that can resolve playable media URLs.
abstract class StreamProvider {
  String get id;
  String get name;
  int get priority;

  /// Resolves a direct, playable StreamSource for a movie or TV episode.
  Future<StreamSource?> resolve({
    required int tmdbId,
    required String title,
    required bool isTv,
    int? season,
    int? episode,
    int? year,
    int? expectedRuntimeMinutes,
    bool isShortFilm = false,
    String? originalLanguage,
    CancelToken? cancelToken,
  });
}
