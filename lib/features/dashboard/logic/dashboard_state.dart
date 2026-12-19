import 'package:equatable/equatable.dart';
import 'package:nova_iptv/core/database/app_database.dart';

class DashboardState extends Equatable {
  final List<StreamEntry> favorites;
  final List<StreamEntry> continueWatching;
  final StreamEntry? spotlightItem;
  final bool isLoading;
  final String? errorMessage;

  const DashboardState({
    this.favorites = const [],
    this.continueWatching = const [],
    this.spotlightItem,
    this.isLoading = false,
    this.errorMessage,
  });

  DashboardState copyWith({
    List<StreamEntry>? favorites,
    List<StreamEntry>? continueWatching,
    StreamEntry? spotlightItem,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
  }) {
    return DashboardState(
      favorites: favorites ?? this.favorites,
      continueWatching: continueWatching ?? this.continueWatching,
      spotlightItem: spotlightItem ?? this.spotlightItem,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  List<Object?> get props => [
        favorites,
        continueWatching,
        spotlightItem,
        isLoading,
        errorMessage,
      ];
}
