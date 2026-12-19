import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:nova_iptv/core/database/app_database.dart';
import 'package:nova_iptv/core/di/service_locator.dart';
import 'package:nova_iptv/core/models/parsed_stream_item.dart';
import 'live_tv_state.dart';

class LiveTvCubit extends Cubit<LiveTvState> {
  final AppDatabase _db;
  int _requestId = 0;

  LiveTvCubit({AppDatabase? database})
      : _db = database ?? ServiceLocator.instance.database,
        super(const LiveTvState()) {
    loadCategories();
  }

  void _safeEmit(LiveTvState next) {
    if (!isClosed) emit(next);
  }

  Future<void> loadCategories() async {
    final reqId = ++_requestId;
    _safeEmit(state.copyWith(isLoading: true, clearError: true));
    try {
      final cats = await _db.getCategoryNames(StreamType.live);
      if (reqId != _requestId) return;
      if (cats.isEmpty) {
        _safeEmit(state.copyWith(
          categories: const [],
          selectedCategory: '',
          channels: const [],
          clearActiveChannel: true,
          isLoading: false,
        ));
        return;
      }

      final initialCategory = cats.first;
      final channels = await _db.getStreamsByCategory(initialCategory, StreamType.live);
      if (reqId != _requestId) return;

      _safeEmit(state.copyWith(
        categories: cats,
        selectedCategory: initialCategory,
        channels: channels,
        activeChannel: channels.isNotEmpty ? channels.first : null,
        clearActiveChannel: channels.isEmpty,
        isLoading: false,
      ));
    } catch (e) {
      if (reqId != _requestId) return;
      _safeEmit(state.copyWith(
        isLoading: false,
        errorMessage: 'Failed to load live categories: $e',
      ));
    }
  }

  Future<void> selectCategory(String category) async {
    if (state.selectedCategory == category && state.channels.isNotEmpty) return;

    final reqId = ++_requestId;
    _safeEmit(state.copyWith(isLoading: true, selectedCategory: category, clearError: true));
    try {
      final channels = await _db.getStreamsByCategory(category, StreamType.live);
      if (reqId != _requestId) return;
      _safeEmit(state.copyWith(
        channels: channels,
        activeChannel: channels.isNotEmpty ? channels.first : null,
        clearActiveChannel: channels.isEmpty,
        isLoading: false,
      ));
    } catch (e) {
      if (reqId != _requestId) return;
      _safeEmit(state.copyWith(
        isLoading: false,
        errorMessage: 'Failed to load channels for $category: $e',
      ));
    }
  }

  void selectChannel(StreamEntry channel) {
    if (state.activeChannel?.id == channel.id) return;
    _safeEmit(state.copyWith(activeChannel: channel));
  }

  Future<void> toggleFavorite(StreamEntry channel) async {
    try {
      final newFavoriteStatus = !channel.isFavorite;
      await _db.setFavorite(channel.id, newFavoriteStatus);

      final updatedChannels = state.channels.map((c) {
        if (c.id == channel.id) {
          return c.copyWith(isFavorite: newFavoriteStatus);
        }
        return c;
      }).toList();

      StreamEntry? updatedActiveChannel = state.activeChannel;
      if (updatedActiveChannel?.id == channel.id) {
        updatedActiveChannel = updatedActiveChannel?.copyWith(isFavorite: newFavoriteStatus);
      }

      _safeEmit(state.copyWith(
        channels: updatedChannels,
        activeChannel: updatedActiveChannel,
      ));
    } catch (e) {
      _safeEmit(state.copyWith(errorMessage: 'Failed to update favorite: $e'));
    }
  }
}
