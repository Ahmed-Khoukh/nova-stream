import 'package:equatable/equatable.dart';
import 'package:nova_iptv/core/database/app_database.dart';
import 'package:nova_iptv/core/models/parsed_stream_item.dart';
import 'package:nova_iptv/features/vod/data/models/tmdb_media_item.dart';

enum MoviesTab { movies, tvSeries, turkishDrama, iptv }

class MoviesState extends Equatable {
  final MoviesTab selectedTab;
  final bool isLoading;
  final String searchQuery;
  final List<TmdbMediaItem> trendingMovies;
  final List<TmdbMediaItem> trendingTvSeries;
  final List<TmdbMediaItem> turkishDrama;
  final List<TmdbMediaItem> searchResults;
  final List<StreamEntry> iptvMovies;
  final List<String> iptvCategories;
  final String selectedIptvCategory;
  final StreamType iptvContentType;
  final bool hasMoreIptv;
  final bool isLoadingMoreIptv;
  final String? errorMessage;

  const MoviesState({
    this.selectedTab = MoviesTab.movies,
    this.isLoading = false,
    this.searchQuery = '',
    this.trendingMovies = const [],
    this.trendingTvSeries = const [],
    this.turkishDrama = const [],
    this.searchResults = const [],
    this.iptvMovies = const [],
    this.iptvCategories = const [],
    this.selectedIptvCategory = '',
    this.iptvContentType = StreamType.movie,
    this.hasMoreIptv = false,
    this.isLoadingMoreIptv = false,
    this.errorMessage,
  });

  List<TmdbMediaItem> get currentTmdbItems {
    if (searchQuery.isNotEmpty) {
      return searchResults;
    }
    switch (selectedTab) {
      case MoviesTab.movies:
        return trendingMovies;
      case MoviesTab.tvSeries:
        return trendingTvSeries;
      case MoviesTab.turkishDrama:
        return turkishDrama;
      case MoviesTab.iptv:
        return const [];
    }
  }

  MoviesState copyWith({
    MoviesTab? selectedTab,
    bool? isLoading,
    String? searchQuery,
    List<TmdbMediaItem>? trendingMovies,
    List<TmdbMediaItem>? trendingTvSeries,
    List<TmdbMediaItem>? turkishDrama,
    List<TmdbMediaItem>? searchResults,
    List<StreamEntry>? iptvMovies,
    List<String>? iptvCategories,
    String? selectedIptvCategory,
    StreamType? iptvContentType,
    bool? hasMoreIptv,
    bool? isLoadingMoreIptv,
    String? errorMessage,
    bool clearError = false,
  }) {
    return MoviesState(
      selectedTab: selectedTab ?? this.selectedTab,
      isLoading: isLoading ?? this.isLoading,
      searchQuery: searchQuery ?? this.searchQuery,
      trendingMovies: trendingMovies ?? this.trendingMovies,
      trendingTvSeries: trendingTvSeries ?? this.trendingTvSeries,
      turkishDrama: turkishDrama ?? this.turkishDrama,
      searchResults: searchResults ?? this.searchResults,
      iptvMovies: iptvMovies ?? this.iptvMovies,
      iptvCategories: iptvCategories ?? this.iptvCategories,
      selectedIptvCategory: selectedIptvCategory ?? this.selectedIptvCategory,
      iptvContentType: iptvContentType ?? this.iptvContentType,
      hasMoreIptv: hasMoreIptv ?? this.hasMoreIptv,
      isLoadingMoreIptv: isLoadingMoreIptv ?? this.isLoadingMoreIptv,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  List<Object?> get props => [
        selectedTab,
        isLoading,
        searchQuery,
        trendingMovies,
        trendingTvSeries,
        turkishDrama,
        searchResults,
        iptvMovies,
        iptvCategories,
        selectedIptvCategory,
        iptvContentType,
        hasMoreIptv,
        isLoadingMoreIptv,
        errorMessage,
      ];
}
