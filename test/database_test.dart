import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/core/database/app_database.dart';
import 'package:nova_iptv/core/models/parsed_stream_item.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  group('AppDatabase Unit Tests', () {
    test('batch inserts streams and queries by category', () async {
      const items = [
        ParsedStreamItem(
          id: 'ch_1',
          title: 'Al Jazeera News',
          streamUrl: 'http://test.com/1.m3u8',
          categoryName: 'News',
          type: StreamType.live,
        ),
        ParsedStreamItem(
          id: 'ch_2',
          title: 'BBC News',
          streamUrl: 'http://test.com/2.m3u8',
          categoryName: 'News',
          type: StreamType.live,
        ),
        ParsedStreamItem(
          id: 'mov_1',
          title: 'Interstellar',
          streamUrl: 'http://test.com/interstellar.mp4',
          categoryName: 'Sci-Fi',
          type: StreamType.movie,
        ),
      ];

      await db.replaceCatalogPreservingUserState(items);

      // Verify category streams
      final newsChannels = await db.getStreamsByCategory('News', StreamType.live);
      expect(newsChannels.length, 2);
      expect(newsChannels.first.title, 'Al Jazeera News');

      // Verify category names
      final categories = await db.getCategoryNames(StreamType.live);
      expect(categories, contains('News'));
      expect(categories, isNot(contains('Sci-Fi'))); // Sci-Fi is a movie
    });

    test('searches streams by substring and handles Arabic script', () async {
      const items = [
        ParsedStreamItem(
          id: '1',
          title: 'beIN SPORTS 1 HD',
          streamUrl: 'http://test.com/1.m3u8',
          categoryName: 'Sports',
          type: StreamType.live,
        ),
        ParsedStreamItem(
          id: '2',
          title: 'قناة الجزيرة الإخبارية',
          streamUrl: 'http://test.com/2.m3u8',
          categoryName: 'News',
          type: StreamType.live,
        ),
        ParsedStreamItem(
          id: '3',
          title: 'Sky Cinema Action',
          streamUrl: 'http://test.com/3.m3u8',
          categoryName: 'Movies',
          type: StreamType.movie,
        ),
      ];

      await db.replaceCatalogPreservingUserState(items);

      final searchResults = await db.searchStreams('bein');
      expect(searchResults.length, 1);

      final arabicResults = await db.searchStreams('الجزيرة');
      expect(arabicResults.length, 1);
      expect(arabicResults.first.title, 'قناة الجزيرة الإخبارية');

      final movieSearch = await db.searchStreams('cinema', type: StreamType.movie);
      expect(movieSearch.length, 1);
      expect(movieSearch.first.title, 'Sky Cinema Action');
    });

    test('toggles favorites and updates watch position without wiping on re-sync', () async {
      const items = [
        ParsedStreamItem(
          id: 'mov_100',
          title: 'Inception',
          streamUrl: 'http://test.com/inception.mp4',
          categoryName: 'Action',
          type: StreamType.movie,
        ),
      ];

      await db.replaceCatalogPreservingUserState(items);

      // Set favorite
      await db.setFavorite('mov_100', true);
      final favs = await db.getFavorites();
      expect(favs.length, 1);
      expect(favs.first.id, 'mov_100');

      // Update watch position
      await db.upsertPlaybackPosition(
        id: 'mov_100',
        title: 'Inception',
        streamUrl: 'http://test.com/inception.mp4',
        positionSeconds: 1200,
        durationSeconds: 7200,
      );

      final continueWatching = await db.getContinueWatching();
      expect(continueWatching.length, 1);
      expect(continueWatching.first.lastPositionSeconds, 1200);

      // Re-insert the same item (simulate refreshing playlist)
      await db.replaceCatalogPreservingUserState(items);

      // Verify that favorite status and playback position are NOT wiped out
      final favsAfterReinsert = await db.getFavorites();
      expect(favsAfterReinsert.length, 1);
      expect(favsAfterReinsert.first.id, 'mov_100');

      final continueWatchingAfterReinsert = await db.getContinueWatching();
      expect(continueWatchingAfterReinsert.length, 1);
      expect(continueWatchingAfterReinsert.first.lastPositionSeconds, 1200);
    });

    test('orders continue watching by updatedAt in descending order', () async {
      const items = [
        ParsedStreamItem(
          id: 'mov_A',
          title: 'Movie A',
          streamUrl: 'http://test.com/a.mp4',
          categoryName: 'Movies',
          type: StreamType.movie,
        ),
        ParsedStreamItem(
          id: 'mov_B',
          title: 'Movie B',
          streamUrl: 'http://test.com/b.mp4',
          categoryName: 'Movies',
          type: StreamType.movie,
        ),
      ];

      await db.replaceCatalogPreservingUserState(items);

      // Watch Movie A first
      await db.upsertPlaybackPosition(
        id: 'mov_A',
        title: 'Movie A',
        streamUrl: 'http://test.com/a.mp4',
        positionSeconds: 300,
        durationSeconds: 6000,
        updatedAt: DateTime(2026, 10, 31, 10, 0, 0),
      );

      // Watch Movie B second
      await db.upsertPlaybackPosition(
        id: 'mov_B',
        title: 'Movie B',
        streamUrl: 'http://test.com/b.mp4',
        positionSeconds: 500,
        durationSeconds: 7000,
        updatedAt: DateTime(2026, 10, 31, 10, 5, 0),
      );

      final cw = await db.getContinueWatching();
      expect(cw.length, 2);
      expect(cw.first.id, 'mov_B', reason: 'Most recently watched movie should appear first');
      expect(cw.last.id, 'mov_A');
    });

    test('resets completed items (>= 92%) and hides them from continue watching', () async {
      await db.upsertPlaybackPosition(
        id: 'tmdb_550',
        title: 'Fight Club',
        streamUrl: 'http://test.com/fightclub.mp4',
        logoUrl: 'https://image.tmdb.org/fightclub.jpg',
        positionSeconds: 7800,
        durationSeconds: 8340, // ~93.5%
      );

      expect(await db.getPlaybackPosition('tmdb_550'), 0);
      expect(await db.getContinueWatching(), isEmpty);
    });

    test('deduplicates TV series episodes per show keeping latest and supports clearPlaybackPosition', () async {
      await db.upsertPlaybackPosition(
        id: 'tmdb_100_s1_e1',
        title: 'Show One',
        streamUrl: 'http://test.com/s1e1.mp4',
        streamType: 'series',
        positionSeconds: 400,
        durationSeconds: 2600,
        updatedAt: DateTime(2026, 12, 1, 10, 0),
      );
      await db.upsertPlaybackPosition(
        id: 'tmdb_100_s1_e2',
        title: 'Show One',
        streamUrl: 'http://test.com/s1e2.mp4',
        streamType: 'series',
        positionSeconds: 600,
        durationSeconds: 2600,
        updatedAt: DateTime(2026, 12, 1, 11, 0),
      );

      final cw = await db.getContinueWatching();
      expect(cw.length, 1);
      expect(cw.first.id, 'tmdb_100_s1_e2');
      expect(await db.getPlaybackPosition('tmdb_100_s1_e2'), 600);

      await db.clearPlaybackPosition('tmdb_100_s1_e2');
      expect(await db.getPlaybackPosition('tmdb_100_s1_e2'), 0);
      expect(await db.getPlaybackPosition('tmdb_100_s1_e1'), 0);
      expect(await db.getContinueWatching(), isEmpty);
    });
  });
}
