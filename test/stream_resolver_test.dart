import 'package:flutter_test/flutter_test.dart';
import 'package:nova_iptv/features/vod/data/sources/stream_provider_config.dart';
import 'package:nova_iptv/features/vod/domain/models/stream_source.dart';

void main() {
  group('StreamSource Entity Tests', () {
    test('instantiates with correct fields and default values', () {
      const source = StreamSource(
        url: 'https://cdn.example.com/master.m3u8',
        serverName: 'Server 1',
      );

      expect(source.url, 'https://cdn.example.com/master.m3u8');
      expect(source.serverName, 'Server 1');
      expect(source.quality, '1080p');
      expect(source.audioType, StreamAudioType.original);
      expect(source.headers, isNull);
    });

    test('supports custom headers and dubbed audio type', () {
      const headers = {'Referer': 'https://provider.com/'};
      const source = StreamSource(
        url: 'https://cdn.example.com/dubbed.mp4',
        serverName: 'Dubbed Mirror',
        quality: '720p',
        audioType: StreamAudioType.dubbed,
        headers: headers,
        subtitleUrl: 'https://cdn.example.com/ar.vtt',
      );

      expect(source.quality, '720p');
      expect(source.audioType, StreamAudioType.dubbed);
      expect(source.headers?['Referer'], 'https://provider.com/');
      expect(source.subtitleUrl, 'https://cdn.example.com/ar.vtt');
      expect(source.toString(), contains('Dubbed Mirror'));
    });
  });

  group('StreamProviderConfig Tests', () {
    test('default providers list has multiple fallback servers with priorities', () {
      final providers = StreamProviderConfig.defaultProviders;
      expect(providers.length, greaterThanOrEqualTo(3));

      for (var i = 0; i < providers.length - 1; i++) {
        expect(providers[i].priority, lessThanOrEqualTo(providers[i + 1].priority));
      }
    });

    test('builds correct movie and TV URLs for each provider', () {
      const vidlink = StreamProviderConfig(
        id: 'vidlink',
        name: 'VidLink',
        baseUrl: 'https://vidlink.pro',
        priority: 1,
      );
      expect(vidlink.buildMovieUrl(550), 'https://vidlink.pro/movie/550');
      expect(vidlink.buildTvUrl(1399, 2, 5), 'https://vidlink.pro/tv/1399/2/5');

      const embedsu = StreamProviderConfig(
        id: 'embedsu',
        name: 'EmbedSU',
        baseUrl: 'https://embed.su',
        priority: 2,
      );
      expect(embedsu.buildMovieUrl(550), 'https://embed.su/embed/movie/550');
      expect(embedsu.buildTvUrl(1399, 1, 1), 'https://embed.su/embed/tv/1399/1/1');

      const multiembed = StreamProviderConfig(
        id: 'multiembed',
        name: 'MultiEmbed',
        baseUrl: 'https://multiembed.mov',
        priority: 3,
      );
      expect(multiembed.buildMovieUrl(550), 'https://multiembed.mov/?video_id=550&tmdb=1');
      expect(multiembed.buildTvUrl(1399, 3, 2), 'https://multiembed.mov/?video_id=1399&tmdb=1&s=3&e=2');

      const autoembed = StreamProviderConfig(
        id: 'autoembed',
        name: 'AutoEmbed',
        baseUrl: 'https://player.autoembed.cc',
        priority: 4,
      );
      expect(autoembed.buildMovieUrl(550), 'https://player.autoembed.cc/embed/movie/550');
      expect(autoembed.buildTvUrl(1399, 4, 8), 'https://player.autoembed.cc/embed/tv/1399/4/8');
    });

    test('providers contain required browser headers', () {
      for (final p in StreamProviderConfig.defaultProviders) {
        expect(p.defaultHeaders, contains('User-Agent'));
        expect(p.defaultHeaders, contains('Referer'));
      }
    });
  });
}
