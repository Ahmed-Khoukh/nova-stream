import 'package:equatable/equatable.dart';
import 'package:nova_iptv/core/database/app_database.dart';

class LiveTvState extends Equatable {
  final List<String> categories;
  final String selectedCategory;
  final List<StreamEntry> channels;
  final StreamEntry? activeChannel;
  final bool isLoading;
  final String? errorMessage;

  const LiveTvState({
    this.categories = const [],
    this.selectedCategory = '',
    this.channels = const [],
    this.activeChannel,
    this.isLoading = false,
    this.errorMessage,
  });

  LiveTvState copyWith({
    List<String>? categories,
    String? selectedCategory,
    List<StreamEntry>? channels,
    StreamEntry? activeChannel,
    bool clearActiveChannel = false,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
  }) {
    return LiveTvState(
      categories: categories ?? this.categories,
      selectedCategory: selectedCategory ?? this.selectedCategory,
      channels: channels ?? this.channels,
      activeChannel: clearActiveChannel ? null : (activeChannel ?? this.activeChannel),
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  List<Object?> get props => [
        categories,
        selectedCategory,
        channels,
        activeChannel,
        isLoading,
        errorMessage,
      ];
}
