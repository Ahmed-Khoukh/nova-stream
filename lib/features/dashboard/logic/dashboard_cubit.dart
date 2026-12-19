import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:nova_iptv/core/database/app_database.dart';
import 'package:nova_iptv/core/di/service_locator.dart';
import 'package:nova_iptv/core/models/parsed_stream_item.dart';
import 'package:nova_iptv/features/vod/data/sources/tmdb_service.dart';
import 'dashboard_state.dart';

class DashboardCubit extends Cubit<DashboardState> {
  final AppDatabase _db;
  final TmdbService _tmdb;
  StreamSubscription<List<StreamEntry>>? _continueSub;
  StreamSubscription<List<StreamEntry>>? _favoritesSub;

  DashboardCubit({
    AppDatabase? database,
    TmdbService? tmdbService,
  })  : _db = database ?? ServiceLocator.instance.database,
        _tmdb = tmdbService ?? ServiceLocator.instance.tmdbService,
        super(const DashboardState()) {
    _continueSub = _db.watchContinueWatching().listen(
      (items) => _safeEmit(state.copyWith(continueWatching: items)),
      onError: (Object e) => debugPrint('[DashboardCubit] Continue watching stream error: $e'),
    );
    _favoritesSub = _db.watchFavorites().listen(
      (items) => _safeEmit(state.copyWith(favorites: items)),
      onError: (Object e) => debugPrint('[DashboardCubit] Favorites stream error: $e'),
    );
    loadDashboard();
  }

  void _safeEmit(DashboardState next) {
    if (!isClosed) emit(next);
  }

  Future<void> removeFromContinueWatching(String id) async {
    try {
      await _db.clearPlaybackPosition(id);
    } catch (e) {
      debugPrint('[DashboardCubit] Error removing Continue Watching item: $e');
      _safeEmit(state.copyWith(errorMessage: 'Failed to remove item: $e'));
    }
  }

  @override
  Future<void> close() async {
    await _continueSub?.cancel();
    await _favoritesSub?.cancel();
    return super.close();
  }

  Future<void> loadDashboard() async {
    _safeEmit(state.copyWith(isLoading: true, clearError: true));
    try {
      final firstStreams = await Future.wait([
        _db.getFirstStream(StreamType.movie),
        _db.getFirstStream(StreamType.live),
      ]);
      final firstMovie = firstStreams[0];
      final firstLive = firstStreams[1];

      StreamEntry? spotlight = firstMovie ?? firstLive;

      if (spotlight == null) {
        try {
          final trending = await _tmdb.getTrendingMovies();
          if (trending.isNotEmpty) {
            final top = trending.first;
            spotlight = StreamEntry(
              id: 'tmdb_${top.id}',
              title: top.title,
              streamUrl: '',
              logoUrl: top.backdropUrl ?? top.posterUrl,
              categoryName: 'Free Trending Cinema',
              streamType: 'cinema',
              isFavorite: false,
              lastPositionSeconds: 0,
              durationSeconds: 0,
              updatedAt: DateTime.now(),
            );
          }
        } catch (e) {
          debugPrint('[DashboardCubit] Error fetching trending movies for spotlight: $e');
        }
      }

      _safeEmit(state.copyWith(
        spotlightItem: spotlight,
        isLoading: false,
      ));
    } catch (e) {
      debugPrint('[DashboardCubit] Error loading dashboard data: $e');
      _safeEmit(state.copyWith(
        isLoading: false,
        errorMessage: 'Failed to load dashboard data: $e',
      ));
    }
  }
}
