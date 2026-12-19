import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/core/database/app_database.dart';
import 'package:nova_iptv/core/models/parsed_stream_item.dart';
import 'package:nova_iptv/features/dashboard/logic/dashboard_cubit.dart';
import 'package:nova_iptv/features/vod/data/models/tmdb_media_item.dart';
import 'package:nova_iptv/features/vod/data/sources/tmdb_service.dart';

class FakeDashboardTmdbService extends TmdbService {
  FakeDashboardTmdbService() : super(dio: Dio());

  @override
  Future<List<TmdbMediaItem>> getTrendingMovies() async {
    return const [
      TmdbMediaItem(
        id: 999,
        title: 'Avatar: The Way of Water',
        overview: 'Jake Sully lives with his newfound family formed on the extrasolar moon Pandora.',
        isMovie: true,
        rating: 7.7,
        releaseDate: '2022-12-14',
      ),
    ];
  }
}

void main() {
  late AppDatabase db;
  late FakeDashboardTmdbService fakeTmdb;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    fakeTmdb = FakeDashboardTmdbService();
  });

  tearDown(() async {
    await db.close();
  });

  group('DashboardCubit Tests', () {
    test('loads database favorites, continue watching, and movie spotlight', () async {
      await db.replaceCatalogPreservingUserState(const [
        ParsedStreamItem(
          id: 'fav_live_1',
          title: 'Sky Sports',
          streamUrl: 'http://stream.test/sky.m3u8',
          categoryName: 'Sports',
          type: StreamType.live,
        ),
        ParsedStreamItem(
          id: 'vod_1',
          title: 'Oppenheimer',
          streamUrl: 'http://stream.test/oppenheimer.mp4',
          categoryName: 'Movies',
          type: StreamType.movie,
        ),
      ]);

      await db.setFavorite('fav_live_1', true);
      await db.upsertPlaybackPosition(
        id: 'vod_1',
        title: 'Oppenheimer',
        streamUrl: 'http://stream.test/oppenheimer.mp4',
        positionSeconds: 1200,
        durationSeconds: 7200,
      );

      final cubit = DashboardCubit(database: db, tmdbService: fakeTmdb);
      await Future.delayed(const Duration(milliseconds: 50));

      expect(cubit.state.favorites.length, 1);
      expect(cubit.state.favorites.first.title, 'Sky Sports');
      expect(cubit.state.continueWatching.length, 1);
      expect(cubit.state.continueWatching.first.title, 'Oppenheimer');
      expect(cubit.state.spotlightItem, isNotNull);
      expect(cubit.state.spotlightItem?.title, 'Oppenheimer');
      expect(cubit.state.isLoading, false);

      await cubit.close();
    });

    test('falls back to TMDB trending cinema when local database has no spotlight', () async {
      // Empty database
      final cubit = DashboardCubit(database: db, tmdbService: fakeTmdb);
      await Future.delayed(const Duration(milliseconds: 50));

      expect(cubit.state.favorites, isEmpty);
      expect(cubit.state.continueWatching, isEmpty);
      expect(cubit.state.spotlightItem, isNotNull);
      expect(cubit.state.spotlightItem?.id, 'tmdb_999');
      expect(cubit.state.spotlightItem?.title, 'Avatar: The Way of Water');
      expect(cubit.state.spotlightItem?.streamType, 'cinema');

      await cubit.close();
    });

    test('reactively updates continue watching on new progress and removal', () async {
      final cubit = DashboardCubit(database: db, tmdbService: fakeTmdb);
      await Future.delayed(const Duration(milliseconds: 50));
      expect(cubit.state.continueWatching, isEmpty);

      await db.upsertPlaybackPosition(
        id: 'tmdb_777_s2_e3',
        title: 'Dark',
        streamUrl: 'http://stream.test/dark.mp4',
        logoUrl: 'https://image.tmdb.org/dark.jpg',
        categoryName: 'TV Series',
        streamType: 'series',
        positionSeconds: 900,
        durationSeconds: 3000,
      );
      await Future.delayed(const Duration(milliseconds: 50));

      expect(cubit.state.continueWatching.length, 1);
      expect(cubit.state.continueWatching.first.id, 'tmdb_777_s2_e3');
      expect(cubit.state.continueWatching.first.logoUrl, 'https://image.tmdb.org/dark.jpg');

      await cubit.removeFromContinueWatching('tmdb_777_s2_e3');
      await Future.delayed(const Duration(milliseconds: 50));

      expect(cubit.state.continueWatching, isEmpty);
      await cubit.close();
    });
  });
}
