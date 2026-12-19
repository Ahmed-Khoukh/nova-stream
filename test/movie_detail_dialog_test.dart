import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/features/movies/ui/widgets/movie_detail_dialog.dart';
import 'package:nova_iptv/features/movies/ui/widgets/tv_series_detail_dialog.dart';
import 'package:nova_iptv/features/vod/data/models/tmdb_media_item.dart';
import 'package:nova_iptv/features/vod/data/sources/tmdb_service.dart';

class _ErrorOnceTmdbService extends TmdbService {
  bool failEpisodes = true;

  _ErrorOnceTmdbService() : super(dio: Dio());

  @override
  Future<int> getTvShowSeasonCount(int tvId) async => 1;

  @override
  Future<List<TmdbEpisode>> getTvSeasonEpisodes(int tvId, int seasonNumber) async {
    if (failEpisodes) throw Exception('network offline');
    return const [
      TmdbEpisode(id: 1, episodeNumber: 1, seasonNumber: 1, name: 'Pilot', overview: '', rating: 8.0),
    ];
  }
}

void main() {
  testWidgets('MovieDetailDialog renders upcoming title without RenderFlex overflow in compact layout', (tester) async {
    // Simulate narrow mobile/compact screen (width: 320)
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    const upcomingMovie = TmdbMediaItem(
      id: 1283515,
      title: 'Avatar 3',
      overview: 'Jake Sully and Neytiri face new threats on Pandora.',
      rating: 8.5,
      releaseDate: '2027-12-18',
      isMovie: true,
      originalLanguage: 'en',
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MovieDetailDialog(movie: upcomingMovie),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Verify dialog renders
    expect(find.text('Avatar 3'), findsOneWidget);
    expect(find.text('Upcoming (2027)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('MovieDetailDialog renders wide layout without overflow', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    const releasedMovie = TmdbMediaItem(
      id: 550,
      title: 'Fight Club',
      overview: 'An insomniac office worker and a devil-may-care soap maker form an underground fight club.',
      rating: 8.4,
      releaseDate: '1999-10-15',
      isMovie: true,
      originalLanguage: 'en',
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MovieDetailDialog(movie: releasedMovie),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Fight Club'), findsOneWidget);
    expect(find.text('Watch Free (1080p)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('TvSeriesDetailDialog shows Retry on episode fetch error and blocks upcoming playback', (tester) async {
    final tmdb = _ErrorOnceTmdbService();
    const upcomingShow = TmdbMediaItem(
      id: 9001,
      title: 'Future Show',
      overview: 'Coming soon.',
      rating: 0,
      releaseDate: '2028-05-01',
      isMovie: false,
      originalLanguage: 'en',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TvSeriesDetailDialog(series: upcomingShow, tmdbService: tmdb),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Retry'), findsOneWidget);
    expect(find.textContaining('Play Season'), findsNothing);

    tmdb.failEpisodes = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Pilot'), findsOneWidget);

    await tester.tap(find.text('Pilot'));
    await tester.pump();
    expect(find.textContaining('upcoming series'), findsOneWidget);
    expect(find.byType(TvSeriesDetailDialog), findsOneWidget);
  });
}
