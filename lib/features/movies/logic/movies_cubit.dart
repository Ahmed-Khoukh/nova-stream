import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:nova_iptv/core/database/app_database.dart';
import 'package:nova_iptv/core/di/service_locator.dart';
import 'package:nova_iptv/core/models/parsed_stream_item.dart';
import 'package:nova_iptv/features/vod/data/sources/tmdb_service.dart';
import 'movies_state.dart';

class MoviesCubit extends Cubit<MoviesState> {
  static const int iptvPageSize = 100;

  final TmdbService _tmdb;
  final AppDatabase _db;
  Timer? _debounceTimer;
  int _requestSeq = 0;

  void _safeEmit(MoviesState next) {
    if (!isClosed) emit(next);
  }

  MoviesCubit({
    TmdbService? tmdbService,
    AppDatabase? database,
    MoviesTab initialTab = MoviesTab.movies,
    StreamType initialIptvContentType = StreamType.movie,
  })  : _tmdb = tmdbService ?? ServiceLocator.instance.tmdbService,
        _db = database ?? ServiceLocator.instance.database,
        super(MoviesState(selectedTab: initialTab, iptvContentType: initialIptvContentType)) {
    loadCurrentTab();
  }

  void selectTab(MoviesTab tab) {
    final previousTab = state.selectedTab;
    if (previousTab == tab) return;
    _safeEmit(state.copyWith(selectedTab: tab, clearError: true));
    if (state.searchQuery.isNotEmpty && (previousTab == MoviesTab.iptv) == (tab == MoviesTab.iptv)) {
      return;
    }
    loadCurrentTab();
  }

  void selectIptvContentType(StreamType type) {
    if (state.iptvContentType == type) return;
    _safeEmit(state.copyWith(
      iptvContentType: type,
      selectedIptvCategory: '',
      iptvCategories: const [],
      clearError: true,
    ));
    loadCurrentTab();
  }

  void selectIptvCategory(String category) {
    if (state.selectedIptvCategory == category) return;
    _safeEmit(state.copyWith(selectedIptvCategory: category, clearError: true));
    loadCurrentTab();
  }

  void onSearchChanged(String query) {
    _debounceTimer?.cancel();
    final trimmed = query.trim();
    if (trimmed == state.searchQuery) return;

    if (trimmed.isEmpty) {
      clearSearch();
      return;
    }

    _debounceTimer = Timer(const Duration(milliseconds: 400), () {
      executeSearch(trimmed);
    });
  }

  void clearSearch() {
    _debounceTimer?.cancel();
    _requestSeq++;
    _safeEmit(state.copyWith(searchQuery: '', searchResults: const [], clearError: true));
    loadCurrentTab();
  }

  Future<void> executeSearch(String query) async {
    _debounceTimer?.cancel();
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      clearSearch();
      return;
    }

    final seq = ++_requestSeq;
    _safeEmit(state.copyWith(isLoading: true, searchQuery: trimmed, clearError: true));
    try {
      if (state.selectedTab == MoviesTab.iptv) {
        final results = await _db.searchStreams(trimmed, type: state.iptvContentType);
        if (seq != _requestSeq) return;
        _safeEmit(state.copyWith(
          iptvMovies: results,
          hasMoreIptv: false,
          isLoadingMoreIptv: false,
          isLoading: false,
        ));
      } else {
        final results = await _tmdb.searchMedia(trimmed);
        if (seq != _requestSeq) return;
        _safeEmit(state.copyWith(searchResults: results, isLoading: false));
      }
    } catch (e) {
      if (seq != _requestSeq) return;
      _safeEmit(state.copyWith(
        isLoading: false,
        errorMessage: 'Search failed: $e',
      ));
    }
  }

  Future<void> loadCurrentTab() async {
    final query = state.searchQuery;
    if (query.isNotEmpty) {
      await executeSearch(query);
      return;
    }

    final seq = ++_requestSeq;
    _safeEmit(state.copyWith(isLoading: true, clearError: true));

    try {
      switch (state.selectedTab) {
        case MoviesTab.movies:
          if (state.trendingMovies.isEmpty) {
            final list = await _tmdb.getTrendingMovies();
            if (seq != _requestSeq) return;
            _safeEmit(state.copyWith(trendingMovies: list, isLoading: false));
          } else {
            _safeEmit(state.copyWith(isLoading: false));
          }
          break;

        case MoviesTab.tvSeries:
          if (state.trendingTvSeries.isEmpty) {
            final list = await _tmdb.getTrendingTvSeries();
            if (seq != _requestSeq) return;
            _safeEmit(state.copyWith(trendingTvSeries: list, isLoading: false));
          } else {
            _safeEmit(state.copyWith(isLoading: false));
          }
          break;

        case MoviesTab.turkishDrama:
          if (state.turkishDrama.isEmpty) {
            final list = await _tmdb.getTurkishDrama();
            if (seq != _requestSeq) return;
            _safeEmit(state.copyWith(turkishDrama: list, isLoading: false));
          } else {
            _safeEmit(state.copyWith(isLoading: false));
          }
          break;

        case MoviesTab.iptv:
          final cats = await _db.getCategoryNames(state.iptvContentType);
          if (seq != _requestSeq) return;
          final effectiveCat = cats.contains(state.selectedIptvCategory) ? state.selectedIptvCategory : '';
          final list = await _db.getStreamsPage(
            type: state.iptvContentType,
            category: effectiveCat.isEmpty ? null : effectiveCat,
            limit: iptvPageSize,
            offset: 0,
          );
          if (seq != _requestSeq) return;
          _safeEmit(state.copyWith(
            iptvCategories: cats,
            selectedIptvCategory: effectiveCat,
            iptvMovies: list,
            hasMoreIptv: list.length == iptvPageSize,
            isLoadingMoreIptv: false,
            isLoading: false,
          ));
          break;
      }
    } catch (e) {
      if (seq != _requestSeq) return;
      _safeEmit(state.copyWith(
        isLoading: false,
        errorMessage: 'Failed to load media: $e',
      ));
    }
  }

  Future<void> loadMoreIptv() async {
    if (state.selectedTab != MoviesTab.iptv ||
        state.searchQuery.isNotEmpty ||
        !state.hasMoreIptv ||
        state.isLoadingMoreIptv ||
        state.isLoading) {
      return;
    }

    final seq = _requestSeq;
    _safeEmit(state.copyWith(isLoadingMoreIptv: true));
    try {
      final nextPage = await _db.getStreamsPage(
        type: state.iptvContentType,
        category: state.selectedIptvCategory.isEmpty ? null : state.selectedIptvCategory,
        limit: iptvPageSize,
        offset: state.iptvMovies.length,
      );
      if (seq != _requestSeq) return;
      _safeEmit(state.copyWith(
        iptvMovies: [...state.iptvMovies, ...nextPage],
        hasMoreIptv: nextPage.length == iptvPageSize,
        isLoadingMoreIptv: false,
      ));
    } catch (e) {
      if (seq != _requestSeq) return;
      _safeEmit(state.copyWith(
        isLoadingMoreIptv: false,
        errorMessage: 'Failed to load more items: $e',
      ));
    }
  }

  @override
  Future<void> close() {
    _debounceTimer?.cancel();
    return super.close();
  }
}
