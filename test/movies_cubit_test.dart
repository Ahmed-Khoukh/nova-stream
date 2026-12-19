import 'dart:async';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/core/database/app_database.dart';
import 'package:nova_iptv/core/models/parsed_stream_item.dart';
import 'package:nova_iptv/features/movies/logic/movies_cubit.dart';
import 'package:nova_iptv/features/movies/logic/movies_state.dart';
import 'package:nova_iptv/features/vod/data/models/tmdb_media_item.dart';
import 'package:nova_iptv/features/vod/data/sources/tmdb_service.dart';

class FakeTmdbService extends TmdbService {
  Completer<List<TmdbMediaItem>>? moviesGate;
  int searchCalls = 0;

  FakeTmdbService() : super(dio: Dio());

  @override
  Future<List<TmdbMediaItem>> getTrendingMovies() async {
    if (moviesGate != null) return moviesGate!.future;
    return const [
      TmdbMediaItem(
        id: 101,
        title: 'Inception',
        overview: 'Dream thief heist',
        isMovie: true,
        rating: 8.8,
        releaseDate: '2010-07-16',
      ),
      TmdbMediaItem(
        id: 102,
        title: 'Interstellar',
        overview: 'Space exploration wormhole',
        isMovie: true,
        rating: 8.7,
        releaseDate: '2014-11-07',
      ),
    ];
  }

  @override
  Future<List<TmdbMediaItem>> getTrendingTvSeries() async {
    return const [
      TmdbMediaItem(
        id: 201,
        title: 'Breaking Bad',
        overview: 'Chemistry teacher turned kingpin',
        isMovie: false,
        rating: 9.5,
        releaseDate: '2008-01-20',
      ),
    ];
  }

  @override
  Future<List<TmdbMediaItem>> getTurkishDrama() async {
    return const [
      TmdbMediaItem(
        id: 301,
        title: 'Kurulus Osman',
        overview: 'Ottoman historical drama',
        isMovie: false,
        originalLanguage: 'tr',
        rating: 8.2,
        releaseDate: '2019-11-20',
      ),
    ];
  }

  @override
  Future<List<TmdbMediaItem>> searchMedia(String query) async {
    searchCalls++;
    if (query.contains('Inception')) {
      return const [
        TmdbMediaItem(
          id: 101,
          title: 'Inception',
          overview: 'Dream thief heist',
          isMovie: true,
          rating: 8.8,
          releaseDate: '2010-07-16',
        ),
      ];
    }
    return const [];
  }
}

void main() {
  late AppDatabase db;
  late FakeTmdbService fakeTmdb;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    fakeTmdb = FakeTmdbService();

      await db.replaceCatalogPreservingUserState(const [
        ParsedStreamItem(
          id: 'mov_1',
          title: 'The Dark Knight',
          streamUrl: 'http://stream.test/tdk.mp4',
          categoryName: 'Movies الأفلام',
          type: StreamType.movie,
        ),
        ParsedStreamItem(
          id: 'mov_2',
          title: 'Gladiator',
          streamUrl: 'http://stream.test/gladiator.mp4',
          categoryName: 'Action Movies',
          type: StreamType.movie,
        ),
        ParsedStreamItem(
          id: 'ser_1',
          title: 'Chernobyl',
          streamUrl: 'xtream://series_info/501',
          categoryName: 'Drama Series',
          type: StreamType.series,
        ),
      ]);
  });

  tearDown(() async {
    await db.close();
  });

  group('MoviesCubit Tests', () {
    test('initializes and loads trending movies by default', () async {
      final cubit = MoviesCubit(tmdbService: fakeTmdb, database: db);
      await Future.delayed(const Duration(milliseconds: 50));

      expect(cubit.state.selectedTab, MoviesTab.movies);
      expect(cubit.state.trendingMovies.length, 2);
      expect(cubit.state.trendingMovies.first.title, 'Inception');
      expect(cubit.state.isLoading, false);

      await cubit.close();
    });

    test('selectTab switches tab and loads corresponding media', () async {
      final cubit = MoviesCubit(tmdbService: fakeTmdb, database: db);
      await Future.delayed(const Duration(milliseconds: 50));

      cubit.selectTab(MoviesTab.tvSeries);
      await Future.delayed(const Duration(milliseconds: 50));

      expect(cubit.state.selectedTab, MoviesTab.tvSeries);
      expect(cubit.state.trendingTvSeries.length, 1);
      expect(cubit.state.trendingTvSeries.first.title, 'Breaking Bad');

      cubit.selectTab(MoviesTab.turkishDrama);
      await Future.delayed(const Duration(milliseconds: 50));

      expect(cubit.state.selectedTab, MoviesTab.turkishDrama);
      expect(cubit.state.turkishDrama.length, 1);
      expect(cubit.state.turkishDrama.first.title, 'Kurulus Osman');

      await cubit.close();
    });

    test('selectTab to IPTV loads movie items from Drift database', () async {
      final cubit = MoviesCubit(tmdbService: fakeTmdb, database: db);
      await Future.delayed(const Duration(milliseconds: 50));

      cubit.selectTab(MoviesTab.iptv);
      await Future.delayed(const Duration(milliseconds: 50));

      expect(cubit.state.selectedTab, MoviesTab.iptv);
      expect(cubit.state.iptvMovies.length, 2);
      expect(cubit.state.iptvMovies.map((m) => m.title), containsAll(['The Dark Knight', 'Gladiator']));

      await cubit.close();
    });

    test('fast tab switch drops stale response, blank search clears, and TMDB tab switch skips duplicate search',
        () async {
      fakeTmdb.moviesGate = Completer<List<TmdbMediaItem>>();
      final cubit = MoviesCubit(tmdbService: fakeTmdb, database: db);
      expect(cubit.state.isLoading, isTrue);

      cubit.selectTab(MoviesTab.turkishDrama);
      await Future.delayed(const Duration(milliseconds: 30));
      expect(cubit.state.selectedTab, MoviesTab.turkishDrama);
      expect(cubit.state.isLoading, isFalse);

      // Slow initial Movies failure arrives late -> ignored.
      fakeTmdb.moviesGate!.completeError(Exception('late timeout'));
      await Future.delayed(const Duration(milliseconds: 20));
      expect(cubit.state.errorMessage, isNull);
      expect(cubit.state.turkishDrama.first.title, 'Kurulus Osman');

      await cubit.executeSearch('Inception');
      expect(fakeTmdb.searchCalls, 1);
      cubit.selectTab(MoviesTab.tvSeries);
      await Future.delayed(const Duration(milliseconds: 20));
      expect(fakeTmdb.searchCalls, 1);

      await cubit.executeSearch('   ');
      await Future.delayed(const Duration(milliseconds: 20));
      expect(cubit.state.searchQuery, '');
      expect(cubit.state.searchResults, isEmpty);

      await cubit.close();
    });

    test('executeSearch queries TMDB for movies and updates searchResults', () async {
      final cubit = MoviesCubit(tmdbService: fakeTmdb, database: db);
      await Future.delayed(const Duration(milliseconds: 50));

      await cubit.executeSearch('Inception');

      expect(cubit.state.searchQuery, 'Inception');
      expect(cubit.state.searchResults.length, 1);
      expect(cubit.state.searchResults.first.title, 'Inception');
      expect(cubit.state.currentTmdbItems.length, 1);

      cubit.clearSearch();
      await Future.delayed(const Duration(milliseconds: 50));

      expect(cubit.state.searchQuery, '');
      expect(cubit.state.searchResults, isEmpty);
      expect(cubit.state.currentTmdbItems.length, 2); // Resets to trending movies

      await cubit.close();
    });

    test('executeSearch on IPTV tab searches local Drift streams', () async {
      final cubit = MoviesCubit(tmdbService: fakeTmdb, database: db);
      await Future.delayed(const Duration(milliseconds: 50));

      cubit.selectTab(MoviesTab.iptv);
      await Future.delayed(const Duration(milliseconds: 50));

      await cubit.executeSearch('Gladiator');

      expect(cubit.state.searchQuery, 'Gladiator');
      expect(cubit.state.iptvMovies.length, 1);
      expect(cubit.state.iptvMovies.first.title, 'Gladiator');

      await cubit.close();
    });

    test('IPTV tab filters by category and switches to IPTV series', () async {
      final cubit = MoviesCubit(tmdbService: fakeTmdb, database: db, initialTab: MoviesTab.iptv);
      await Future.delayed(const Duration(milliseconds: 50));

      expect(cubit.state.iptvCategories, ['Action Movies', 'Movies الأفلام']);
      expect(cubit.state.iptvMovies.length, 2);

      cubit.selectIptvCategory('Action Movies');
      await Future.delayed(const Duration(milliseconds: 50));
      expect(cubit.state.iptvMovies.length, 1);
      expect(cubit.state.iptvMovies.single.title, 'Gladiator');

      cubit.selectIptvContentType(StreamType.series);
      await Future.delayed(const Duration(milliseconds: 50));
      expect(cubit.state.iptvContentType, StreamType.series);
      expect(cubit.state.iptvCategories, ['Drama Series']);
      expect(cubit.state.iptvMovies.single.title, 'Chernobyl');

      await cubit.close();
    });
  });
}
