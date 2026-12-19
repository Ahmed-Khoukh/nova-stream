import 'dart:async';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/core/database/app_database.dart';
import 'package:nova_iptv/core/models/parsed_stream_item.dart';
import 'package:nova_iptv/features/live_tv/logic/live_tv_cubit.dart';

class _RaceTestDb extends AppDatabase {
  final Completer<List<StreamEntry>> newsCompleter = Completer<List<StreamEntry>>();

  _RaceTestDb() : super(NativeDatabase.memory());

  @override
  Future<List<String>> getCategoryNames(StreamType type) async =>
      ['Initial', 'News الأخبار', 'Sports الرياضة'];

  @override
  Future<List<StreamEntry>> getStreamsByCategory(String category, StreamType type) async {
    if (category == 'News الأخبار') {
      return newsCompleter.future;
    }
    if (category == 'Sports الرياضة') {
      return [
        StreamEntry(
          id: 'sports_1',
          title: 'beIN SPORTS 1',
          streamUrl: 'http://stream.test/bein1.m3u8',
          categoryName: 'Sports الرياضة',
          streamType: 'live',
          isFavorite: false,
          lastPositionSeconds: 0,
          durationSeconds: 0,
          updatedAt: DateTime(2026, 12, 16),
        ),
      ];
    }
    return const [];
  }
}

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.replaceCatalogPreservingUserState(const [
      ParsedStreamItem(
        id: 'news_1',
        title: 'Al Jazeera',
        streamUrl: 'http://stream.test/aljazeera.m3u8',
        categoryName: 'News الأخبار',
        type: StreamType.live,
      ),
      ParsedStreamItem(
        id: 'news_2',
        title: 'BBC Arabic',
        streamUrl: 'http://stream.test/bbc.m3u8',
        categoryName: 'News الأخبار',
        type: StreamType.live,
      ),
      ParsedStreamItem(
        id: 'sports_1',
        title: 'beIN SPORTS 1',
        streamUrl: 'http://stream.test/bein1.m3u8',
        categoryName: 'Sports الرياضة',
        type: StreamType.live,
      ),
    ]);
  });

  tearDown(() async {
    await db.close();
  });

  group('LiveTvCubit Tests', () {
    test('loads categories and selects initial category and channel', () async {
      final cubit = LiveTvCubit(database: db);
      await Future.delayed(const Duration(milliseconds: 50));

      expect(cubit.state.categories.length, 2);
      expect(cubit.state.selectedCategory, isNotEmpty);
      expect(cubit.state.channels.isNotEmpty, true);
      expect(cubit.state.activeChannel, isNotNull);
      expect(cubit.state.isLoading, false);

      await cubit.close();
    });

    test('selectCategory updates selectedCategory, channels, and activeChannel', () async {
      final cubit = LiveTvCubit(database: db);
      await Future.delayed(const Duration(milliseconds: 50));

      await cubit.selectCategory('Sports الرياضة');

      expect(cubit.state.selectedCategory, 'Sports الرياضة');
      expect(cubit.state.channels.length, 1);
      expect(cubit.state.channels.first.title, 'beIN SPORTS 1');
      expect(cubit.state.activeChannel?.title, 'beIN SPORTS 1');

      await cubit.close();
    });

    test('selectChannel updates activeChannel', () async {
      final cubit = LiveTvCubit(database: db);
      await Future.delayed(const Duration(milliseconds: 50));

      await cubit.selectCategory('News الأخبار');
      expect(cubit.state.channels.length, 2);

      final secondChannel = cubit.state.channels[1];
      cubit.selectChannel(secondChannel);

      expect(cubit.state.activeChannel?.id, secondChannel.id);
      expect(cubit.state.activeChannel?.title, 'BBC Arabic');

      await cubit.close();
    });

    test('toggleFavorite updates favorite flag in database and state', () async {
      final cubit = LiveTvCubit(database: db);
      await Future.delayed(const Duration(milliseconds: 50));

      await cubit.selectCategory('News الأخبار');
      final channel = cubit.state.channels.first;
      expect(channel.isFavorite, false);

      await cubit.toggleFavorite(channel);

      expect(cubit.state.channels.first.isFavorite, true);
      if (cubit.state.activeChannel?.id == channel.id) {
        expect(cubit.state.activeChannel?.isFavorite, true);
      }

      // Check Drift database persistence
      final favorites = await db.getFavorites();
      expect(favorites.any((f) => f.id == channel.id), true);

      // Toggle back
      await cubit.toggleFavorite(cubit.state.channels.first);
      expect(cubit.state.channels.first.isFavorite, false);

      await cubit.close();
    });

    test('selectCategory clears activeChannel on empty category and ignores stale overlapping queries', () async {
      final cubit = LiveTvCubit(database: db);
      await Future.delayed(const Duration(milliseconds: 50));
      expect(cubit.state.activeChannel, isNotNull);

      await cubit.selectCategory('Empty Category');
      expect(cubit.state.selectedCategory, 'Empty Category');
      expect(cubit.state.channels, isEmpty);
      expect(cubit.state.activeChannel, isNull);
      await cubit.close();

      final raceDb = _RaceTestDb();
      final raceCubit = LiveTvCubit(database: raceDb);
      await Future.delayed(const Duration(milliseconds: 30));

      final slowNews = raceCubit.selectCategory('News الأخبار');
      final fastSports = raceCubit.selectCategory('Sports الرياضة');
      await fastSports;

      raceDb.newsCompleter.complete([
        StreamEntry(
          id: 'stale_news',
          title: 'Stale News',
          streamUrl: 'http://stream.test/stale.m3u8',
          categoryName: 'News الأخبار',
          streamType: 'live',
          isFavorite: false,
          lastPositionSeconds: 0,
          durationSeconds: 0,
          updatedAt: DateTime(2026, 12, 16),
        ),
      ]);
      await slowNews;

      expect(raceCubit.state.selectedCategory, 'Sports الرياضة');
      expect(raceCubit.state.channels.single.id, 'sports_1');
      expect(raceCubit.state.activeChannel?.id, 'sports_1');

      await raceCubit.close();
      await raceDb.close();
    });
  });
}
