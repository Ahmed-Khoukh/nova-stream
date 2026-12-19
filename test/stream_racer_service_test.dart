import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/features/vod/data/sources/stream_health_checker.dart';
import 'package:nova_iptv/features/vod/data/sources/stream_racer_service.dart';
import 'package:nova_iptv/features/vod/domain/models/stream_provider.dart';
import 'package:nova_iptv/features/vod/domain/models/stream_source.dart';

class MockStreamProvider implements StreamProvider {
  @override
  final String id;
  @override
  final String name;
  @override
  final int priority;

  final Duration delay;
  final StreamSource? result;

  MockStreamProvider({
    required this.id,
    required this.name,
    required this.priority,
    required this.delay,
    this.result,
  });

  @override
  Future<StreamSource?> resolve({
    required int tmdbId,
    required String title,
    required bool isTv,
    int? season,
    int? episode,
    int? year,
    int? expectedRuntimeMinutes,
    bool isShortFilm = false,
    String? originalLanguage,
    CancelToken? cancelToken,
  }) async {
    await Future.delayed(delay);
    if (cancelToken != null && cancelToken.isCancelled) {
      throw DioException(
        requestOptions: RequestOptions(path: ''),
        type: DioExceptionType.cancel,
      );
    }
    return result;
  }
}

class FakeAlwaysValidHealthChecker extends StreamHealthChecker {
  @override
  Future<StreamHealthResult> check(
    StreamSource source, {
    Duration timeout = const Duration(seconds: 4),
    CancelToken? cancelToken,
  }) async {
    return const StreamHealthResult(
      isValid: true,
      latencyMs: 45,
      statusCode: 200,
      contentType: 'application/x-mpegurl',
    );
  }
}

class FakeFailingHealthChecker extends StreamHealthChecker {
  @override
  Future<StreamHealthResult> check(
    StreamSource source, {
    Duration timeout = const Duration(seconds: 4),
    CancelToken? cancelToken,
  }) async {
    return const StreamHealthResult(
      isValid: false,
      latencyMs: 120,
      statusCode: 500,
      error: 'Server error',
    );
  }
}

void main() {
  group('StreamSource Advanced Model Tests', () {
    test('correctly calculates qualityRank for various resolutions', () {
      const source4k = StreamSource(url: 'https://cdn.com/4k.m3u8', serverName: 'S1', quality: '4K');
      const source1080 = StreamSource(url: 'https://cdn.com/1080.m3u8', serverName: 'S2', quality: '1080p');
      const source720 = StreamSource(url: 'https://cdn.com/720.m3u8', serverName: 'S3', quality: '720p');
      const source480 = StreamSource(url: 'https://cdn.com/480.m3u8', serverName: 'S4', quality: '480p');

      expect(source4k.qualityRank, 2160);
      expect(source1080.qualityRank, 1080);
      expect(source720.qualityRank, 720);
      expect(source480.qualityRank, 480);
    });

    test('copyWith preserves existing attributes while updating target fields', () {
      const original = StreamSource(
        url: 'https://cdn.com/video.m3u8',
        serverName: 'Mirror A',
        quality: '720p',
      );

      final updated = original.copyWith(
        quality: '1080p',
        latencyMs: 65,
        backupSources: [
          const StreamSource(url: 'https://cdn.com/backup.m3u8', serverName: 'Mirror B'),
        ],
      );

      expect(updated.url, 'https://cdn.com/video.m3u8');
      expect(updated.serverName, 'Mirror A');
      expect(updated.quality, '1080p');
      expect(updated.latencyMs, 65);
      expect(updated.backupSources.length, 1);
      expect(updated.backupSources.first.serverName, 'Mirror B');
    });
  });

  group('StreamRacerService Racing Tests', () {
    test('returns null when providers list is empty', () async {
      final racer = StreamRacerService(
        providers: [],
        customHealthChecker: FakeAlwaysValidHealthChecker(),
      );

      final winner = await racer.race(
        tmdbId: 100,
        title: 'Empty Test',
        isTv: false,
      );

      expect(winner, isNull);
    });

    test('prioritizes higher quality 1080p over fast 720p within quality window', () async {
      final fast720p = MockStreamProvider(
        id: 'fast_720',
        name: 'Fast 720p Mirror',
        priority: 1,
        delay: const Duration(milliseconds: 30),
        result: const StreamSource(
          url: 'https://cdn.com/720.m3u8',
          serverName: 'Fast 720p Mirror',
          quality: '720p',
        ),
      );

      final slower1080p = MockStreamProvider(
        id: 'slow_1080',
        name: 'Crisp 1080p Mirror',
        priority: 2,
        delay: const Duration(milliseconds: 100),
        result: const StreamSource(
          url: 'https://cdn.com/1080.m3u8',
          serverName: 'Crisp 1080p Mirror',
          quality: '1080p',
        ),
      );

      final racer = StreamRacerService(
        providers: [fast720p, slower1080p],
        customHealthChecker: FakeAlwaysValidHealthChecker(),
      );

      final winner = await racer.race(
        tmdbId: 550,
        title: 'Fight Club',
        isTv: false,
        qualityWindow: const Duration(milliseconds: 150),
      );

      expect(winner, isNotNull);
      expect(winner!.serverName, 'Crisp 1080p Mirror');
      expect(winner.quality, '1080p');
      expect(winner.backupSources.length, 1);
      expect(winner.backupSources.first.serverName, 'Fast 720p Mirror');
    });

    test('ignores failing health check streams', () async {
      final failingProvider = MockStreamProvider(
        id: 'dead_server',
        name: 'Dead Server',
        priority: 1,
        delay: const Duration(milliseconds: 20),
        result: const StreamSource(
          url: 'https://dead.com/404.m3u8',
          serverName: 'Dead Server',
        ),
      );

      final racer = StreamRacerService(
        providers: [failingProvider],
        customHealthChecker: FakeFailingHealthChecker(),
      );

      final winner = await racer.race(
        tmdbId: 999,
        title: 'Unreachable Title',
        isTv: false,
        qualityWindow: const Duration(milliseconds: 50),
        timeout: const Duration(milliseconds: 200),
      );

      expect(winner, isNull);
    });

    test('preserves winner internal backupSources when combining with runner-ups', () async {
      final winnerProvider = MockStreamProvider(
        id: 'winner_with_backups',
        name: 'Winner Provider',
        priority: 1,
        delay: const Duration(milliseconds: 10),
        result: const StreamSource(
          url: 'https://cdn.com/winner.m3u8',
          serverName: 'Winner Primary',
          quality: '1080p',
          backupSources: [
            StreamSource(url: 'https://cdn.com/winner_bk.m3u8', serverName: 'Winner Internal Backup'),
          ],
        ),
      );

      final runnerUpProvider = MockStreamProvider(
        id: 'runner_up',
        name: 'Runner Up Provider',
        priority: 2,
        delay: const Duration(milliseconds: 30),
        result: const StreamSource(
          url: 'https://cdn.com/runner_up.m3u8',
          serverName: 'Runner Up Stream',
          quality: '720p',
        ),
      );

      final racer = StreamRacerService(
        providers: [winnerProvider, runnerUpProvider],
        customHealthChecker: FakeAlwaysValidHealthChecker(),
      );

      final winner = await racer.race(
        tmdbId: 10,
        title: 'Bleach',
        isTv: true,
        qualityWindow: const Duration(milliseconds: 50),
      );

      expect(winner, isNotNull);
      expect(winner!.url, equals('https://cdn.com/winner.m3u8'));
      expect(winner.backupSources.length, equals(2));
      expect(winner.backupSources.map((s) => s.serverName), contains('Winner Internal Backup'));
      expect(winner.backupSources.map((s) => s.serverName), contains('Runner Up Stream'));
    });

    test('priority 0 short-circuit preserves its own internal backupSources', () async {
      final winnerProvider = MockStreamProvider(
        id: 'priority_0_fast',
        name: 'Hollywood CDN Primary',
        priority: 0,
        delay: const Duration(milliseconds: 10),
        result: const StreamSource(
          url: 'https://macdn.com/primary_1080p.mp4',
          serverName: 'Hollywood Primary',
          quality: '1080p',
          backupSources: [
            StreamSource(url: 'https://macdn.com/secondary_1080p.mp4', serverName: 'Hollywood Secondary CloudFront'),
          ],
        ),
      );

      final slowerProvider = MockStreamProvider(
        id: 'slower_720p',
        name: 'Slower Mirror',
        priority: 1,
        delay: const Duration(milliseconds: 100),
        result: const StreamSource(
          url: 'https://slow.com/720p.m3u8',
          serverName: 'Slower Mirror',
          quality: '720p',
        ),
      );

      final racer = StreamRacerService(
        providers: [winnerProvider, slowerProvider],
        customHealthChecker: FakeAlwaysValidHealthChecker(),
      );

      final winner = await racer.race(
        tmdbId: 10,
        title: 'Inception',
        isTv: false,
      );

      expect(winner, isNotNull);
      expect(winner!.url, equals('https://macdn.com/primary_1080p.mp4'));
      expect(winner.backupSources.length, equals(1));
      expect(winner.backupSources.first.serverName, equals('Hollywood Secondary CloudFront'));
    });

    test('excludeProviderIds skips specified providers during race', () async {
      final excludedFast = MockStreamProvider(
        id: 'turkish_arab_drama',
        name: 'Duplicate Community',
        priority: 0,
        delay: const Duration(milliseconds: 5),
        result: const StreamSource(
          url: 'https://dup.com/wrong.m3u8',
          serverName: 'Excluded',
          quality: '1080p',
        ),
      );
      final includedMoviebox = MockStreamProvider(
        id: 'hollywood_direct',
        name: 'Hollywood Direct',
        priority: 1,
        delay: const Duration(milliseconds: 20),
        result: const StreamSource(
          url: 'https://macdn.com/orig.mp4',
          serverName: 'Hollywood Direct',
          quality: '1080p',
        ),
      );

      final racer = StreamRacerService(
        providers: [excludedFast, includedMoviebox],
        customHealthChecker: FakeAlwaysValidHealthChecker(),
      );

      final winner = await racer.race(
        tmdbId: 219290,
        title: 'Kan Cicekleri',
        isTv: true,
        season: 1,
        episode: 5,
        excludeProviderIds: const {'turkish_arab_drama'},
      );

      expect(winner, isNotNull);
      expect(winner!.url, equals('https://macdn.com/orig.mp4'));
    });

    test('collectAll gathers all healthy deduplicated sources sorted by quality then latency', () async {
      final slow1080 = MockStreamProvider(
        id: 'stremio',
        name: 'Stremio',
        priority: 1,
        delay: const Duration(milliseconds: 20),
        result: const StreamSource(
          url: 'https://stremio.example/1080.m3u8',
          serverName: 'Stremio 1080p',
          quality: '1080p',
          backupSources: [
            StreamSource(url: 'https://stremio.example/720.m3u8', serverName: 'Stremio 720p', quality: '720p'),
          ],
        ),
      );
      final duplicateAnd4k = MockStreamProvider(
        id: 'hollywood_direct',
        name: 'MovieBox',
        priority: 0,
        delay: const Duration(milliseconds: 5),
        result: const StreamSource(
          url: 'https://macdn.example/2160.mp4',
          serverName: 'MovieBox 4K',
          quality: '4K',
          backupSources: [
            StreamSource(url: 'https://stremio.example/1080.m3u8', serverName: 'Duplicate 1080p', quality: '1080p'),
          ],
        ),
      );
      final excluded = MockStreamProvider(
        id: 'turkish_arab_drama',
        name: 'Excluded',
        priority: 2,
        delay: const Duration(milliseconds: 5),
        result: const StreamSource(
          url: 'https://excluded.example/vid.m3u8',
          serverName: 'Excluded',
          quality: '1080p',
        ),
      );

      final racer = StreamRacerService(
        providers: [slow1080, duplicateAnd4k, excluded],
        customHealthChecker: FakeAlwaysValidHealthChecker(),
      );

      final all = await racer.collectAll(
        tmdbId: 219290,
        title: 'Kan Cicekleri',
        isTv: true,
        season: 1,
        episode: 5,
        excludeProviderIds: const {'turkish_arab_drama'},
      );

      expect(all.map((s) => s.url).toList(), equals([
        'https://macdn.example/2160.mp4',
        'https://stremio.example/1080.m3u8',
        'https://stremio.example/720.m3u8',
      ]));
    });
  });
}
